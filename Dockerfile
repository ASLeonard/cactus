FROM quay.io/comparative-genomics-toolkit/ubuntu:22.04 AS builder

# apt dependencies for build
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y build-essential git python3 python3-dev python3-pip zlib1g-dev wget libbz2-dev pkg-config libhdf5-dev liblzo2-dev libtokyocabinet-dev wget liblzma-dev libxml2-dev libssl-dev libpng-dev uuid-dev libcurl4-gnutls-dev libffi-dev python3-virtualenv rsync python-is-python3 libdeflate-dev cmake libjemalloc-dev python3-distutils pybind11-dev autoconf libzstd-dev liblz4-dev libhts-dev libblas-dev liblapack-dev libpcre3-dev gfortran libjansson-dev libboost-dev zstd

# copy cactus
RUN mkdir -p /home/cactus
COPY . /home/cactus
RUN git config --global --add safe.directory '*'

# clean cactus
RUN find /home/cactus -name include.local.mk -exec rm -f {} \; && \
	 cd /home/cactus && rm -rf bin/* && make clean -j $(nproc)
	 
# Make sure abpoa doesn't build with -march=native, but something more portable
# Todo: It would be more portable to use "sse41", but that leads to segfaults in rare cases
# https://github.com/yangao07/abPOA/issues/26
ENV avx2=1

# This image is distributed, so pin include.mk's portable baseline explicitly rather than
# leaning on it being the default: it says what this build requires, it keeps the image and
# the binary release selecting the same thing, and it beats CACTUS_NATIVE_BUILD if that ever
# arrives from the environment.  The value itself stays in include.mk; this only selects it.
ARG CACTUS_PORTABLE_BUILD=1
ARG CACTUS_ARCH=""
ARG CACTUS_TUNE=""
ARG CACTUS_LTO=""
ENV CACTUS_PORTABLE_BUILD=${CACTUS_PORTABLE_BUILD} \
    CACTUS_ARCH=${CACTUS_ARCH} \
    CACTUS_TUNE=${CACTUS_TUNE} \
    CACTUS_LTO=${CACTUS_LTO}

# install Phast and enable halPhyloP compilation
RUN cd /home/cactus && ./build-tools/downloadPhast
ENV ENABLE_PHYLOP=1

# Install UCSC browser libraries to compile UDC
# remote access.  The browser common.mk file checks for
RUN cd /home/cactus && ./build-tools/downloadUcscLib
ENV ENABLE_UDC=1
ENV KENTSRC=/home/cactus/submodules/kent/src

# build cactus binaries
RUN cd /home/cactus && (if [ -n "${CACTUS_ARCH}" ]; then unset avx2; fi; make -j $(nproc))

# download open-licenses kent binaries used by hal for assembly hubs and / or chains,
# plus tools needed by cactus-phast for annotation preprocessing
RUN cd /home/cactus/bin && for i in wigToBigWig faToTwoBit bedToBigBed bigBedToBed axtChain pslPosTarget bedSort hgGcPercent mafToBigMaf hgLoadMafSummary hgLoadChain genePredSingleCover gff3ToGenePred gtfToGenePred; do wget -nv http://hgdownload.cse.ucsc.edu/admin/exe/linux.x86_64/${i}; chmod ugo+x ${i}; done

# download tools used for pangenome pipeline
RUN cd /home/cactus && (if [ -n "${CACTUS_ARCH}" ]; then unset avx2; fi; ./build-tools/downloadPangenomeTools)

# download tools used for working with MAF
RUN cd /home/cactus && (if [ -n "${CACTUS_ARCH}" ]; then unset avx2; fi; ./build-tools/downloadMafTools)

# remove test executables
RUN cd /home/cactus/bin && rm -f *test *tests *Test *Tests

# make the binaries smaller by removing debug symbols (but leave them in cactus_consolidated)
RUN /bin/bash -O extglob -c "cd /home/cactus && strip -d bin/!(cactus_consolidated) 2> /dev/null || true"

# stage runtime shared libraries (e.g. libvcflib.so*, libwfa2.so*) without static .a archives
RUN mkdir -p /home/cactus/runtime_lib && \
	 find /home/cactus/lib -maxdepth 1 \( -name '*.so' -o -name '*.so.*' \) -exec cp -a {} /home/cactus/runtime_lib/ \; && \
	 strip -d /home/cactus/runtime_lib/*.so* 2> /dev/null || true

# build cactus python3
RUN cd /home/cactus && rm -rf cactus_env && \
	 python3 -m virtualenv -p python3 cactus_env  && \
	 . cactus_env/bin/activate && \
	 python3 -m pip install -U setuptools pip && \
	 python3 -m pip install -U -r ./toil-requirement.txt && \
	 python3 -m pip install -U .
	 
# prep the hal python install which is not part of the setup
RUN rm -rf /home/cactus/hal_lib && \
	 rsync -avm --include='*.py' -f 'hide,! */' /home/cactus/submodules/hal /home/cactus/hal_lib

# Create a thinner final Docker image in which only the binaries and necessary data exist.
FROM quay.io/comparative-genomics-toolkit/ubuntu:22.04

# apt dependencies for runtime
RUN apt-get update && DEBIAN_FRONTEND=noninteractive apt-get install -y --no-install-recommends git python3 python3-pip python3-distutils zlib1g libbz2-1.0 net-tools libhdf5-103 liblzo2-2 libtokyocabinet9 libkrb5-3 libk5crypto3 time liblzma5 libcurl4 libcurl4-gnutls-dev libxml2 libgomp1 libffi7 parallel libdeflate0 libjemalloc2 libatomic1 libhts3 rsync liblz4-1 libzstd1 libjansson4 libpng16-16 libuuid1

# required for ubuntu22 but won't work anywhere else
RUN bash -c "if ! command -v catchsegv > /dev/null; then apt-get install glibc-tools; fi" && rm -rf /var/lib/apt/lists/*

# copy cactus runtime essentials (note: important cactus_env keeps its path)
RUN mkdir /home/cactus && mkdir /home/cactus/lib
COPY --from=builder /home/cactus/cactus_env /home/cactus/cactus_env
COPY --from=builder /home/cactus/hal_lib/hal /home/cactus/hal
COPY --from=builder /home/cactus/bin /home/cactus/bin
COPY --from=builder /home/cactus/runtime_lib/ /home/cactus/lib/

# update the environment
ENV PATH="/home/cactus/cactus_env/bin:/home/cactus/bin:$PATH"
ENV PYTHONPATH="/home/cactus"
ENV LD_LIBRARY_PATH="/home/cactus/lib"

# verify dynamic linking of all runtime binaries and sanity-check cactus + pangenome entrypoints
RUN for i in /home/cactus/bin/* ; do \
	 if [ -f "${i}" ] && ldd "${i}" 2>/dev/null | grep -q "not found"; then \
		 echo "ERROR: missing shared library for ${i}:" >&2; \
		 ldd "${i}" >&2; \
		 exit 1; \
	 fi; \
done && \
for tool in cactus_consolidated cPecanRealign cPecanLastz hal2vg vcfwave minigraph odgi taffy mafComparator; do \
	 test -x "/home/cactus/bin/${tool}" || { echo "ERROR: missing /home/cactus/bin/${tool}" >&2; exit 1; }; \
done && \
cactus --help >/dev/null && \
cactus-pangenome --help >/dev/null && \
python3 -c "import cactus, toil, pysam, edlib; assert hasattr(pysam, 'CMATCH')"

# wrapper.sh is used when running using the docker image with --binariesMode docker
RUN mkdir /opt/cactus/
COPY runtime/wrapper.sh /opt/cactus/
RUN chmod 777 /opt/cactus/wrapper.sh

# log the memory usage (with --realTimeLogging) for local commands
ENV CACTUS_LOG_MEMORY=1

# remember we're in a docker to help with error handling
ENV CACTUS_INSIDE_CONTAINER=1

# UCSC convention is to work in /data
RUN mkdir -p /data
WORKDIR /data

# Toil needs a writable HOME dir (which it may not have with docker run -u)
RUN mkdir -p /home/cactus_user && chmod 777 /home/cactus_user
ENV HOME="/home/cactus_user"
