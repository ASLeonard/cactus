rootPath = .

include ${rootPath}/include.mk

modules = api setup caf bar hal reference pipeline preprocessor

# submodules are in multiple pass to handle dependencies cactus2hal being dependent on
# both cactus and sonLib
# jemalloc is conditionally added based on include.mk settings
submodules1 = sonLib cPecan hal matchingAndOrdering pinchesAndCacti abPOA lastz paffy red collapse-bubble FASTGA FASTAN alntools pgrealign centrolign
ifeq ($(minipoa),on)
submodules1 += minipoa
endif
submodules2 = cactus2hal
submodules = ${submodules1} ${submodules2}

git_commit ?= $(shell git rev-parse HEAD)
dockstore = quay.io/comparative-genomics-toolkit
name = ${dockstore}/cactus
tag = ${git_commit}
runtime_fullpath = $(realpath runtime)

# FIXME: this is also built by setup.py need to sort this out
versionPy = src/cactus/shared/version.py

CWD = ${PWD}

# these must be absolute, as used in submodules.
export sonLibRootDir = ${CWD}/submodules/sonLib
.PHONY: all pangenome maf all_libs all_progs all.% clean clean.% selfClean suball suball1 suball2 suball.% subclean.% arch-flags lto-flags toolchain-cc toolchain-cxx toolchain-ar toolchain-ranlib

# Pinned, because make's default goal is whatever rule comes first and a helper target
# above "all" would silently turn a bare "make" into a no-op that still exits 0.
.DEFAULT_GOAL := all

# The CPU baseline, for the build-tools/download* shell scripts.  They build tools that end
# up in the same release as everything make builds, so they need the same flags -- but they
# are shell, and CACTUS_ARCH_FLAGS is a make variable set in include.mk.  Rather than have
# each script re-implement the arm/legacy/x86 selection and drift out of sync, they ask here.
arch-flags:
	@echo '${CACTUS_ARCH_FLAGS}'

lto-flags:
	@echo '${CACTUS_LTO_FLAGS}'

toolchain-cc:
	@echo '${CC}'

toolchain-cxx:
	@echo '${CXX}'

toolchain-ar:
	@echo '${AR}'

toolchain-ranlib:
	@echo '${RANLIB}'

##
# Building.  Declarative dependency graph so make -j overlaps submodules, libs, and progs.
##
${BINDIR} ${LIBDIR} ${INCLDIR}:
	mkdir -p $@

all: suball1 all_progs suball2

pangenome: all
	env -u MAKEFLAGS ./build-tools/downloadPangenomeTools ${STATIC_CHECK}

maf: all
	env -u MAKEFLAGS ./build-tools/downloadMafTools ${STATIC_CHECK}

# Note: hdf5 from apt doesn't seem to work for static builds.  It should be installed
# from source and configured with "--enable-static --disable-shared", then have its
# bin put at the front of PATH
static:
	CFLAGS="$${CFLAGS} -static" \
	CXXFLAGS="$${CXXFLAGS} -static" \
	LIBS="-static" \
	KC_OPTIONS="--enable-lzo --enable-static --disable-shared" \
	KT_OPTIONS="--without-lua --enable-static --disable-shared" \
	${MAKE} all

# mash and hspZ are not static: mash as its release binary is not, and hspZ as no CUDA program can be (it is linked
# to the NVIDIA driver's libcuda.so.1, and so to the C library)
check-static: static
	if [ $(shell ls bin/* | grep -v -e mash -e hspZ | xargs ldd 2>& 1 | grep "not a dynamic" | wc -l) = $(shell ls bin/* | grep -v -e mash -e hspZ | wc -l) ] ; then\
		echo "ldd verified that all files in bin/ are static";\
	else\
		echo "ldd found dynamic linked binary in bin/";\
		exit 1;\
	fi

all_libs: ${modules:%=all_libs.%}
all_progs: all_libs ${modules:%=all_progs.%}

all_libs.%: | ${LIBDIR}
	${MAKE} -C $* all_libs
all_progs.%: | ${BINDIR} ${LIBDIR}
	${MAKE} -C $* all_progs

# Cross-tier module and submodule dependencies so parallel -j builds stay correct without
# sequential ${MAKE} barriers.  LDLIBS links cactusLibs, sonLibLibs, abpoa, minipoa and
# jemalloc into module programs, so all_progs.% waits on all_libs (which transitively waits
# on those submodules).
all_libs.blastLib: all_libs.api
all_libs.api: suball.sonLib suball.jemalloc
all_libs.setup: all_libs.api
all_libs.caf: all_libs.api suball.pinchesAndCacti suball.paffy suball.jemalloc
all_libs.bar: all_libs.caf suball.cPecan suball.abPOA $(if $(filter on,$(minipoa)),suball.minipoa)
all_libs.reference: all_libs.api suball.matchingAndOrdering suball.jemalloc
all_libs.hal: all_libs.reference
${modules:%=all_progs.%}: all_libs

##
# tests, see DEVELOPMENT.md for environment variables controling tests.
##

# Python tests
testModules = \
    progressive/outgroupTest.py \
    hal/cactus_validateTest.py \
    maf/cactus_phastTest.py \
    paf/pafTest.py \
    paf/cactus_hspzTest.py \
    preprocessor/cactus_preprocessorTest.py \
    preprocessor/checkPreprocessedSequenceTest.py \
    preprocessor/lastzRepeatMasking/cactus_lastzRepeatMaskTest.py \
    progressive/multiCactusTreeTest.py \
    refmap/cactus_graphmap_extendTest.py \
    refmap/end_pinsTest.py \
    refmap/cactus_panpatchTest.py \
    refmap/pangenome_exclusionsTest.py \
    refmap/telomere_anchorsTest.py \
    update/cactus_update_prepareTest.py

# Unit tests (just collecting everything in bin/ with "test" in the name)
unitTests = \
	cactus_barTests \
	cactusAPITests \
	cactus_halGeneratorTests \
	stCafTests \
	stPinchesAndCactiTests \
	stPipelineTests \
	matchingAndOrderingTests \
	referenceTests \
	cPecanLibTests \
	sonLibTests \

#paffyTests \ # This is removed for now

# if running travis or gitlab, we want output to go to stdout/stderr so it can
# be seen in the log file, as opposed to individual files, which are much
# easier to read when running tests in parallel.
ifeq (${TRAVIS}${GITLAB_CI},) 
define testErrOut
     >& ${testLogDir}/$(basename $(notdir $*)).log
endef
else
    testErrOut =
endif

export PATH := ${CWD}/bin:${PATH}
export PYTHONPATH = ${CWD}/submodules/sonLib/src:${CWD}/submodules:${CWD}/src
pytestOpts = --tb=native --durations=0 -rsx
testOutDir = test-output
testLogDir = ${testOutDir}/logs

# parallel tests don't currenty work, not all cases of collission have
# been fixed
.NOTPARALLEL: test test_blast test_nonblast
test: ${testModules:%=%_runtest} ${unitTests:%=%_run_unit_test}
test_blast: ${testModules:%=%_runtest_blast}
test_nonblast: ${testModules:%=%_runtest_nonblast}
hal_test:
	cd ${CWD}/submodules/hal && make test

# run one test and save output
%_runtest: ${versionPy}
	@mkdir -p ${testLogDir}
	${PYTHON} -m pytest ${pytestOpts} src/cactus/$* ${testErrOut}

%_runtest_blast: ${versionPy}
	@mkdir -p ${testLogDir}
	${PYTHON} -m pytest ${pytestOpts} src/cactus/$* --suite=blast ${testErrOut} 

%_runtest_nonblast: ${versionPy}
	@mkdir -p ${testLogDir}
	${PYTHON} -m pytest ${pytestOpts} src/cactus/$* --suite=nonblast ${testErrOut}

%_run_unit_test:
	$*

${versionPy}:
	echo "cactus_commit = '${git_commit}'" >$@

${CWD}/test/mammals-truth.maf:
	cd ${CWD}/test && wget -nv https://raw.githubusercontent.com/UCSantaCruzComputationalGenomicsLab/cactusTestData/master/evolver/mammals/loci1/all.maf -O mammals-truth.maf

${CWD}/test/primates-truth.maf:
	cd ${CWD}/test && wget -nv https://raw.githubusercontent.com/UCSantaCruzComputationalGenomicsLab/cactusTestData/master/evolver/primates/loci1/all.maf -O primates-truth.maf

evolver_test: all ${CWD}/test/mammals-truth.maf ${CWD}/test/primates-truth.maf
# note: make docker needs to be run beforehand
	PYTHONPATH="${CWD}/submodules/" CACTUS_DOCKER_ORG=evolvertestdocker CACTUS_USE_LATEST=1 ${PYTHON} -m pytest ${pytestOpts} test/evolverTest.py

evolver_test_local: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverLocal

evolver_test_fastga_local: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverFastGALocal

evolver_test_prepare_wdl: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrepareWDL

evolver_test_prepare_toil: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrepareToil

evolver_test_prepare_script: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrepareScript

evolver_test_decomposed_local: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverDecomposedLocal

evolver_test_decomposed_matches_whole_local: all
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverDecomposedMatchesWholeLocal

evolver_test_docker: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverDocker

evolver_test_prepare_no_outgroup_docker: all ${CWD}/test/mammals-truth.maf
#note make docker needs to be run beforehand
	PYTHONPATH="${CWD}/submodules/" CACTUS_DOCKER_ORG=evolvertestdocker CACTUS_USE_LATEST=1 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrepareNoOutgroupDocker

evolver_test_prepare_no_outgroup_local: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrepareNoOutgroupLocal

evolver_test_update_node_local: ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverUpdateNodeLocal

evolver_test_update_branch_local: ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverUpdateBranchLocal

evolver_test_mammals_star_local: ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverMammalsStarLocal

evolver_test_poa_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPOALocal

# minipoa, same dataset and tolerance as evolver_test_poa_local, so the two are comparable
evolver_test_minipoa_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverMinipoaLocal

# the mammals head-to-head against evolver_test_local, which runs the same data through abpoa
evolver_test_minipoa_mammals_local: all ${CWD}/test/mammals-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverMinipoaMammalsLocal

# pecan, same dataset and tolerance as evolver_test_poa_local, so the two are comparable
evolver_test_pecan_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPecanLocal

evolver_test_refmap_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverRefmapLocal

evolver_test_primates_pangenome_docker: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=docker CACTUS_DOCKER_MODE=1 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrimatesPangenomeDocker

evolver_test_primates_pangenome_split_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrimatesPangenomeSplitLocal

evolver_test_primates_pangenome_steps_mgsplit_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrimatesPangenomeStepByStepSplitLocal


pangenome_extend_null_test_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testPangenomeExtendNullLocal

pangenome_extend_construction_test_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testPangenomeExtendConstructionLocal

yeast_test_extend_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testYeastPangenomeExtendLocal

evolver_test_primates_pangenome_resume_local: all ${CWD}/test/primates-truth.maf
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testEvolverPrimatesPangenomeResumeLocal

evolver_test_all_local: evolver_test_local evolver_test_prepare_toil evolver_test_decomposed_local evolver_test_prepare_no_outgroup_local evolver_test_poa_local evolver_test_minipoa_local evolver_test_minipoa_mammals_local evolver_test_pecan_local evolver_test_refmap_local evolver_test_mammals_star_local

yeast_test_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testYeastPangenomeLocal

yeast_test_mgsplit_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testYeastPangenomeMgSplitLocal

yeast_test_split_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testYeastPangenomeSplitLocal

yeast_test_step_by_step_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testYeastPangenomeStepByStepLocal

panpatch_test_reference_local:
	PYTHONPATH="${CWD}/submodules/" CACTUS_BINARIES_MODE=local CACTUS_DOCKER_MODE=0 ${PYTHON} -m pytest ${pytestOpts} -s test/evolverTest.py::TestCase::testYeastPanpatchReferenceLocal

##
# clean targets
##
selfClean: ${modules:%=clean.%}
	rm -rf include lib bin libexec ${versionPy} ${testOutDir} testTCDatabase build build-pangenome-tools build-maf-tools

clean.%:
	cd $* && ${MAKE} clean

# jemalloc is not in ${submodules} (it is built by its own rule above, not suball), so it has
# to be named here or make clean leaves its objects and dependency files behind -- and then
# removes lib/libjemalloc.a, so the next make reconfigures jemalloc on top of them.
clean: selfClean ${submodules:%=subclean.%} subclean.jemalloc

##
# submodules
##
suball1: ${submodules1:%=suball.%}
suball2: ${submodules2:%=suball.%}

# Hard link what a submodule built into bin/, lib/ and include/ if it is out of date by mtime, as
# make would judge it.  A bare "ln -f" replaces the directory entry even when nothing changed, which
# moves the mtime of those directories in every make.  A missing source still fails, in ln.
define linkFile
if [ ! -e "$(1)" ] || [ "$(1)" -nt "$(2)" ]; then echo ln -f "$(1)" "$(2)"; ln -f "$(1)" "$(2)" || exit 1; fi
endef
define linkInto
@for f in $(1); do $(call linkFile,$$f,$(2)/$${f##*/}); done
endef

# The touch: sonLib's rule for its daemonize script has the phony cP as a prerequisite, so its
# make recopies the script every time, and bin/ has a hard link to the copy.  Its own make has to
# keep running, so give the copy the source's time stamp back.  Then it only moves if the source
# did.  The fix belongs in sonLib, as an order-only "| cP", which would make this line redundant.
suball.sonLib: | ${BINDIR} ${LIBDIR}
	cd submodules/sonLib && PKG_CONFIG_PATH=${CWD}/lib/pkgconfig:${PKG_CONFIG_PATH} ${archEnvExt} ${MAKE} ${archCC}
	touch -r submodules/sonLib/sonLib_daemonize.py submodules/sonLib/bin/sonLib_daemonize.py
	rm -rf submodules/sonLib/bin/*.dSYM
	$(call linkInto,submodules/sonLib/bin/[a-zA-Z]*,${BINDIR})
	$(call linkInto,submodules/sonLib/lib/*.a,${LIBDIR})

ifeq ($(jemalloc),on)
ifeq (${jemallocSystem},1)
suball.jemalloc:
	@echo "Using system jemalloc (${jemallocLib})"
else
# The clean first: jemalloc's build records each object's header dependencies in src/*.d,
# and a checkout that moves the submodule to another release (5.3.0 -> 5.3.1 dropped
# activity_callback.h) leaves those files naming headers that no longer exist, which the
# next make reports as "No rule to make target ... needed by src/jemalloc.sym.o" after
# configure has run.  The stale Makefile knows what it built; let it remove it.
${LIBDIR}/libjemalloc.a: submodules/jemalloc/src/*.c | ${LIBDIR}
	+cd submodules/jemalloc && \
	  (test -f Makefile && ${MAKE} clean || true) && \
	  env CFLAGS="-O3 -g" CXXFLAGS="-O3 -g" LDFLAGS="" LIBS="" \
	  ./autogen.sh && \
	  env CFLAGS="-O3 -g" CXXFLAGS="-O3 -g" LDFLAGS="" LIBS="" \
	  ./configure --enable-prof --disable-libdl --prefix=${CWD} && \
	  ${MAKE} && ${MAKE} install
	ln -f submodules/jemalloc/lib/libjemalloc.a ${LIBDIR}/

suball.jemalloc: ${LIBDIR}/libjemalloc.a
endif
else
suball.jemalloc:
	@echo "Skipping jemalloc build (disabled on this platform)"
endif

# Isolate pinchesAndCacti, matchingAndOrdering, and cPecan into per-submodule bin/ and lib/
# staging directories instead of letting all three write concurrently into submodules/sonLib/{bin,lib}
# (which previously raced on submodules/sonLib/lib/safesort.h and left cPecanRealign unlinked).
suball.pinchesAndCacti: suball.sonLib | ${BINDIR} ${LIBDIR}
	mkdir -p submodules/pinchesAndCacti/bin submodules/pinchesAndCacti/lib
	cd submodules/pinchesAndCacti && ${archEnv} ${MAKE} \
	    BINDIR=$(CURDIR)/submodules/pinchesAndCacti/bin \
	    LIBDIR=$(CURDIR)/submodules/pinchesAndCacti/lib
	$(call linkFile,submodules/pinchesAndCacti/lib/stPinchesAndCacti.a,${LIBDIR}/stPinchesAndCacti.a)
	$(call linkFile,submodules/pinchesAndCacti/lib/stPinchesAndCacti.a,${sonLibDir}/stPinchesAndCacti.a)
	$(call linkInto,submodules/pinchesAndCacti/lib/*.h,${sonLibDir})
	$(call linkInto,submodules/pinchesAndCacti/bin/[a-zA-Z]*,${BINDIR})

suball.matchingAndOrdering: suball.sonLib | ${BINDIR} ${LIBDIR}
	mkdir -p submodules/matchingAndOrdering/bin submodules/matchingAndOrdering/lib submodules/matchingAndOrdering/tests/testBin
	cd submodules/matchingAndOrdering && ${archEnvExt} ${MAKE} ${archCC} \
	    BINDIR=$(CURDIR)/submodules/matchingAndOrdering/bin \
	    LIBDIR=$(CURDIR)/submodules/matchingAndOrdering/lib
	$(call linkFile,submodules/matchingAndOrdering/lib/matchingAndOrdering.a,${LIBDIR}/matchingAndOrdering.a)
	$(call linkInto,submodules/matchingAndOrdering/bin/[a-zA-Z]*,${BINDIR})

suball.cPecan: suball.sonLib | ${BINDIR} ${LIBDIR}
	mkdir -p submodules/cPecan/bin submodules/cPecan/lib
	sed -i.bak -e 's|\.\./\.\./sonLib/lib/multipleAligner\.h|multipleAligner.h|' submodules/cPecan/tests/pairwiseAlignerTest.c && rm -f submodules/cPecan/tests/pairwiseAlignerTest.c.bak
	cd submodules/cPecan && ${archEnvExt} ${MAKE} ${archCC} INSTALL="install -p" \
	    BINDIR=$(CURDIR)/submodules/cPecan/bin \
	    LIBDIR=$(CURDIR)/submodules/cPecan/lib \
	    installDir=$(CURDIR)/submodules/cPecan/bin
	$(call linkFile,submodules/cPecan/lib/cPecanLib.a,${LIBDIR}/cPecanLib.a)
	$(call linkInto,submodules/cPecan/bin/[a-zA-Z]*,${BINDIR})

suball.cactus2hal: suball.sonLib suball.hal all_libs.api | ${BINDIR}
	cd submodules/cactus2hal && ${archEnv} ${MAKE}
	-$(call linkInto,submodules/cactus2hal/bin/*,bin)

# Spack's h5c++ wrapper echoes debug lines to stdout, which corrupts foo.depend when rules.mk
# redirects stdout (>foo.depend); -MF writes the dependency rule directly from the compiler.
# The fix belongs in hal's rules.mk, which would make the sed below redundant.
suball.hal: suball.sonLib suball.jemalloc | ${BINDIR}
	sed -i.bak -e 's/ -c $$< >$$\*\.depend/ -MF $$*.depend -c $$</' submodules/hal/rules.mk && rm -f submodules/hal/rules.mk.bak
	cd submodules/hal && ${archEnv} LIBS="${jemallocSubLibs}" ${MAKE}
	-$(call linkInto,submodules/hal/bin/*,bin)
	-@$(call linkFile,submodules/hal/lib/libHal.a,submodules/hal/lib/halLib.a)

# abPOA's makefile sets its own CFLAGS, so -static (make static, the binary release) reaches the abpoa
# command's link line through LIB, its list of libraries, instead
suball.abPOA: ${INCLDIR}/simde | ${BINDIR} ${LIBDIR} ${INCLDIR}
	cd submodules/abPOA && env -u CACTUS_ARCH CFLAGS="$(filter-out --pedantic,$(CFLAGS))" ${MAKE} LIB="-lm -lz -lpthread $${LIBS}"
	@if [ -f submodules/abPOA/lib/libabpoa_sse2.a ]; then $(call linkFile,submodules/abPOA/lib/libabpoa_sse2.a,${LIBDIR}/libabpoa.a); fi
	@if [ -f submodules/abPOA/lib/libabpoa_sse41.a ]; then $(call linkFile,submodules/abPOA/lib/libabpoa_sse41.a,${LIBDIR}/libabpoa.a); fi
	@if [ -f submodules/abPOA/lib/libabpoa_avx2.a ]; then $(call linkFile,submodules/abPOA/lib/libabpoa_avx2.a,${LIBDIR}/libabpoa.a); fi
	@if [ -f submodules/abPOA/lib/libabpoa_avx512bw.a ]; then $(call linkFile,submodules/abPOA/lib/libabpoa_avx512bw.a,${LIBDIR}/libabpoa.a); fi
	@if [ -f submodules/abPOA/lib/libabpoa.a ]; then $(call linkFile,submodules/abPOA/lib/libabpoa.a,${LIBDIR}/libabpoa.a); fi
	$(call linkInto,submodules/abPOA/include/*.h,${INCLDIR})
	# the abpoa command, for pgrealign (--pgrealign).  It is named for the SIMD level it was built at, like
	# the library, so take the one just built
	@f=$$(ls -t submodules/abPOA/bin/abpoa* | head -1) && $(call linkFile,$$f,${BINDIR}/abpoa)

# The directory stands for the copy: it is newer than everything it was copied from until one of
# those changes.  find, with no -type, so that a file deleted from simde counts as well, through
# the mtime of the directory it was in.
${INCLDIR}/simde: $(shell find submodules/abPOA/include/simde 2>/dev/null) | ${INCLDIR}
	rm -fr $@ && cp -r submodules/abPOA/include/simde ${INCLDIR}/

# minipoa carries a plain Makefile for this, because cactus does not drive cmake and because
# upstream's CMakeLists picks its SIMD backend by probing the build host.  It reads the same
# avx512bw/avx2/sse41/sse2/armv8 environment variables include.mk exports for abPOA, and produces a
# fixed archive name, so there is no need for abPOA's cascade of if-file-exists links.
# Only minipoa_c.h is published: the rest of minipoa's headers are C++ and bar is C.
suball.minipoa: | ${LIBDIR} ${INCLDIR}
	cd submodules/minipoa && ${archEnv} ${MAKE}
	$(call linkInto,submodules/minipoa/lib/libminipoa.a,${LIBDIR})
	$(call linkInto,submodules/minipoa/include/minipoa_c.h,${INCLDIR})

# A real file target, because the PGO build below starts by running lastz's make clean and so can
# never be a no-op once it starts: as a rule with no file behind it, every make spent about 25 s
# instrumenting, training and recompiling lastz only to arrive at the same binary.  The
# prerequisites are what lastz's own makefile checks.
lastzDepends = ${jemallocDepends} $(wildcard submodules/lastz/src/*.[ch]) submodules/lastz/src/version.mak
ifeq ($(lastzPgo),on)
lastzDepends += build-tools/buildLastzPgo build-tools/lastzPgoTrain
endif

suball.lastz: suball.jemalloc ${BINDIR}/lastz

${BINDIR}/lastz: ${lastzDepends} | ${BINDIR}
# Inject ${LIBS} into lastz's link lines so jemalloc reaches it.  This must not assume the
# link line is still pristine: makeBinRelease seds 's/-lm/-lm -static/g' into this same file
# *before* make runs, and the old pattern here ('-lm -o') then no longer matched, so ${LIBS}
# was silently never injected and every release shipped a lastz without jemalloc.  It looked
# fine in developer trees only because a previous build had already patched the file, which
# is why it survived local testing.  Match around whatever sits between -lm and -o instead,
# skip lines that already have LIBS so repeated builds stay idempotent, and verify.
	cd submodules/lastz/src && sed -i.bak -e '/LIBS/!s/-lm\(.*\) -o \$$@/-lm\1 $${LIBS} -o $$@/' Makefile \
	  && rm -f Makefile.bak && grep -q 'LIBS' Makefile
ifeq ($(lastzPgo),on)
# Profile-guided build: instrument, train on generated input covering each
# parameter bucket, rebuild using the profile.  Worth 8-16%, most of it on the
# --notransition bucket, where the pinned lastz's own optimisations help least.
# buildLastzPgo verifies that a profile was actually produced before the final
# compile -- without that check a failed training run rebuilds cleanly under
# -Wno-missing-profile and silently ships an unprofiled binary.  Any failure
# falls back to a plain build, because a slower lastz beats no lastz.
	@if LASTZ_DIR=$(CURDIR)/submodules/lastz PROFDIR=$(CURDIR)/submodules/lastz/pgo \
	    MAKE="${MAKE}" LIBS="${jemallocSubLibs}" \
	    CFLAGS="$${CFLAGS:-} ${CACTUS_OPT_FLAGS}" LDFLAGS="$${LDFLAGS:-} ${CACTUS_OPT_FLAGS}" ./build-tools/buildLastzPgo ; then \
	    : ; \
	else \
	    echo "lastz: profile-guided build failed, falling back to a plain build" ; \
	    ${MAKE} -C submodules/lastz/src clean >/dev/null 2>&1 || true ; \
	    cd $(CURDIR)/submodules/lastz && ${archEnv} LIBS="${jemallocSubLibs}" ${MAKE} ; \
	fi
	@rm -rf submodules/lastz/pgo submodules/lastz/pgo-train
else
	cd submodules/lastz && ${archEnv} LIBS="${jemallocSubLibs}" ${MAKE}
endif
	ln -f submodules/lastz/src/lastz bin

suball.paffy: suball.jemalloc | ${BINDIR} ${LIBDIR} ${INCLDIR}
	# paffy carries its own sonLib clone, which is put at the commit cactus pins. That clone has only
	# fetched what its own pin needed, so bring the commit over from cactus's checkout first.
	git -C submodules/paffy/submodules/sonLib fetch -q $(CURDIR)/submodules/sonLib HEAD
	git -C submodules/paffy/submodules/sonLib checkout -q $$(git -C submodules/sonLib rev-parse HEAD)
	cd submodules/paffy && ${archEnvExt} LIBS="${jemallocSubLibs}" ${MAKE} ${archCC}
	rm -rf submodules/paffy/bin/*.dSYM
	$(call linkInto,submodules/paffy/bin/[a-zA-Z]*,${BINDIR})
# Not paffy/lib/*.a: that also has sonLib.a and cuTest.a from paffy's nested sonLib clone, and lib/
# takes those two from cactus's own sonLib (suball.sonLib).  Linking both swapped the same two
# files back and forth in every make.
	$(call linkInto,submodules/paffy/lib/stPaf.a submodules/paffy/lib/libsonLib.a,${LIBDIR})
	$(call linkInto,submodules/paffy/inc/*.h,${INCLDIR})

suball.red: suball.jemalloc | ${BINDIR}
	cd submodules/red && sed -i.bak -e '/LIBS/!s/-o \$$(TRed) \$$(OBJS)/-o $$(TRed) $$(OBJS) $$(LIBS)/' src/Makefile && rm -f src/Makefile.bak
	cd submodules/red && CXXFLAGS="$${CXXFLAGS} ${CACTUS_OPT_FLAGS}"${archLtoLd} LIBS="${jemallocSubLibs}" ${MAKE}
	$(call linkInto,submodules/red/bin/Red,${BINDIR})

suball.collapse-bubble: | ${BINDIR}
	chmod +x submodules/collapse-bubble/scripts/merge_duplicates.py
	$(call linkInto,submodules/collapse-bubble/scripts/merge_duplicates.py,${BINDIR})
suball.FASTGA: suball.jemalloc | ${BINDIR}
	cd submodules/FASTGA && sed -i.bak -e '/-lpthread/!s/-lm -lz/-lpthread -lm -lz/g' -e '/LIBS/!s/-lpthread -lm -lz/-lpthread -lm -lz $$(LIBS)/g' Makefile && rm -f Makefile.bak && LIBS="${jemallocSubLibs}" ${MAKE} CC="$${CC:-gcc} ${CACTUS_OPT_FLAGS}" FastGA ALNtoPAF FAtoGDB GIXmake GIXrm
	$(call linkInto,submodules/FASTGA/FastGA,${BINDIR})
	$(call linkInto,submodules/FASTGA/ALNtoPAF,${BINDIR})
	$(call linkInto,submodules/FASTGA/FAtoGDB,${BINDIR})
	$(call linkInto,submodules/FASTGA/GIXmake,${BINDIR})
	$(call linkInto,submodules/FASTGA/GIXrm,${BINDIR})
suball.FASTAN: suball.jemalloc | ${BINDIR}
	cd submodules/FASTAN && sed -i.bak -e 's/-lm -lz/-lm -lpthread -lz/g' -e '/LIBS/!s/-lm -lpthread -lz/-lm -lpthread -lz $$(LIBS)/g' Makefile && rm -f Makefile.bak && LIBS="${jemallocSubLibs}" ${MAKE} CC="$${CC:-gcc} ${CACTUS_OPT_FLAGS}" FasTAN || true
	$(call linkInto,submodules/FASTAN/FasTAN,${BINDIR})
suball.alntools: | ${BINDIR}
	cd submodules/alntools && ${MAKE} CC="$${CC:-gcc} ${CACTUS_OPT_FLAGS}" tanbed
	$(call linkInto,submodules/alntools/tanbed,${BINDIR})

# pgrealign (--pgrealign) is pip installed with cactus from its submodule (setup.py).  Its catalog stage
# compiles its tandem-repeat finders on first use, which a container with no compiler cannot do, so build
# them here from the same sources, as pgrealign would (-O2 -lm), for cactus to name with --trfind and
# --strf: trfind for the longer periods, and strf, pgrealign's reimplementation of the part of TRF that
# RepeatMasker uses, for the short ones.  They take nothing from CFLAGS, which in make static and the
# binary release is exported carrying sonLib's -Werror --pedantic; -static comes in LIBS, which include.mk
# leaves alone
suball.pgrealign: ${BINDIR}/trfind ${BINDIR}/strf

${BINDIR}/trfind ${BINDIR}/strf: ${BINDIR}/%: submodules/pgrealign/pgrealign/c/%.c | ${BINDIR}
	$${CC:-gcc} ${CACTUS_OPT_FLAGS} -O2 -o $@ $< -lm $${LIBS}

# centrolign (--centrolign) is built by its own CMake, in build/centrolign, which leaves its submodule's
# tree clean.  It takes nothing from CFLAGS or CXXFLAGS, which make static and the binary release export
# with sonLib's -Werror --pedantic, and -static comes in LIBS.  jemalloc, which takes a sixth to a quarter off
# its peak memory, goes on the end of the link line (CMAKE_CXX_STANDARD_LIBRARIES): an archive only
# replaces malloc when it comes after the objects that call it
suball.centrolign: suball.jemalloc | ${BINDIR}
	mkdir -p build/centrolign
	cd build/centrolign && CFLAGS="" CXXFLAGS="" LDFLAGS="" cmake $(abspath submodules/centrolign) \
	    -DCMAKE_C_FLAGS="${CACTUS_ARCH_FLAGS}" -DCMAKE_CXX_FLAGS="${CACTUS_ARCH_FLAGS}" \
	    $(if $(filter /%,${AR}),-DCMAKE_AR="${AR}") $(if $(filter /%,${RANLIB}),-DCMAKE_RANLIB="${RANLIB}") \
	    $(if $(strip ${CACTUS_LTO_FLAGS}),-DCMAKE_INTERPROCEDURAL_OPTIMIZATION=ON) \
	    -DCMAKE_EXE_LINKER_FLAGS="$${LIBS}" -DCMAKE_CXX_STANDARD_LIBRARIES="${jemallocSubLibs} -lpthread" && \
	    ${MAKE} centrolign_exec
	$(call linkFile,build/centrolign/centrolign,${BINDIR}/centrolign)

subclean.centrolign:
	rm -rf build/centrolign

ifeq ($(jemalloc),on)
subclean.jemalloc:
	if [ -f submodules/jemalloc/Makefile ]; then cd submodules/jemalloc && ${MAKE} clean || true; fi
else
subclean.jemalloc:
	@echo "Skipping jemalloc clean (disabled on this platform)"
endif

subclean.%:
	if [ $(shell ls submodules/$* | grep -i makefile | wc -l) != 0 ]; then cd submodules/$* && ${MAKE} clean; fi
	@case "$*" in pinchesAndCacti|matchingAndOrdering|cPecan) rm -rf submodules/$*/bin submodules/$*/lib ;; esac

##
# docker
##
docker: Dockerfile
	-docker rmi -f ${name}:latest
	docker build --network=host -t ${name}:${tag} . --build-arg CACTUS_COMMIT=${git_commit}
	docker tag ${name}:${tag} ${name}:latest
	docker tag ${name}:${tag} evolvertestdocker/cactus:latest

# Requires ~/.dockercfg
push: docker
	docker push ${name}:${tag}
	docker push ${name}:latest

push_only:
	docker push ${name}:${tag}
	docker push ${name}:latest

binRelease:
	./build-tools/makeBinRelease
	CACTUS_LEGACY_ARCH=1 ./build-tools/makeBinRelease

srcRelease:
	./build-tools/makeSrcRelease
