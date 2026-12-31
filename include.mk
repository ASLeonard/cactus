SHELL = /bin/bash

##
# Users can set CPPFLAGS, CFLAGS, LIBS to reference external packages.  These
# can be set in environment of config.local.mk.  LDLIBS should not be modified,
# as it is not seen my kyoto configure.
##

# if include.local.mk exists, include it first to set various options
# it should not be checked into git
includeLocal = ${rootPath}/include.local.mk
ifneq ($(wildcard ${includeLocal}),)
   include ${includeLocal}
endif

# special handling to get C++ ABI right on UCSC Centos 6 servers
ifeq (${CXX_ABI_DEF},)
ifneq ($(wildcard /etc/redhat-release),)
ifeq ($(shell hostname -d), gi.ucsc.edu)
    export CXX_ABI_DEF = -D_GLIBCXX_USE_CXX11_ABI=0
endif
endif
endif


#Location of sonLib
BINDIR = ${rootPath}/bin
LIBDIR = ${rootPath}/lib
INCLDIR = ${rootPath}/include

#Modify this variable to set the location of sonLib
sonLibRootDir ?= ${rootPath}/submodules/sonLib
sonLibDir=${sonLibRootDir}/lib

# Record whether the caller/include.local.mk explicitly set CC, AR, or RANLIB before
# sonLib/include.mk runs "RANLIB ?= ranlib" (which changes origin RANLIB to "file").
cactusCcOrigin := $(origin CC)
cactusArOrigin := $(origin AR)
cactusRanlibOrigin := $(origin RANLIB)

include ${sonLibRootDir}/include.mk

#Turn asserts back on in spite of sonLib
#https://github.com/ComparativeGenomicsToolkit/cactus/issues/235
CFLAGS += -UNDEBUG

# Locate libxml2 headers: honor CACTUS_LIBXML2_INCLUDE_PATH if set, otherwise query
# pkg-config / xml2-config (used by HPC module systems, Conda, and Homebrew) before
# falling back to /usr/include/libxml2.
ifeq (${CACTUS_LIBXML2_INCLUDE_PATH},)
	xml2PkgCflags := $(shell pkg-config --cflags-only-I libxml-2.0 2>/dev/null || xml2-config --cflags 2>/dev/null)
	ifneq (${xml2PkgCflags},)
		CFLAGS += ${xml2PkgCflags}
	else
		CFLAGS += -I/usr/include/libxml2
	endif
else
	CFLAGS += -I${CACTUS_LIBXML2_INCLUDE_PATH}
endif

ifndef TARGETOS
  TARGETOS := $(shell uname -s)
endif

# Prefer the compiler's LTO-plugin-aware archiver/ranlib wrappers (gcc-ar/gcc-ranlib or
# llvm-ar/llvm-ranlib) on non-Darwin platforms unless the caller explicitly set AR/RANLIB.
# Resolve relative to ${CC}'s real binary path first so HPC module / Spack toolchains (e.g.
# GCC 12 module on an Ubuntu 22.04 host with system GCC 11) get their own matching plugin,
# and emit full paths so CMake (-DCMAKE_AR / CMAKE_TOOLCHAIN_FILE) accepts them directly.
# Skip Darwin: ld64 expects Apple's /usr/bin/ar symbol tables (which already handle Mach-O
# LLVM bitcode via libLTO).
ifneq ($(TARGETOS), Darwin)
# Align default CC (gcc) with sonLib/include.mk's CXX (g++) so HPC module GCC toolchains
# without a "cc" symlink do not resolve CC to the host OS's /usr/bin/cc (e.g. GCC 11 on
# Ubuntu 22.04 while module gcc/12.2.0 is loaded).
ifneq ($(filter default undefined,${cactusCcOrigin}),)
	_detectedGcc := $(shell command -v gcc 2>/dev/null)
	ifneq (${_detectedGcc},)
		CC = gcc
	endif
endif
define _detectCompilerBinutil
$(shell \
	cc_prog="$$(printf '%s\n' '${CC}' | awk '{print $$1}')"; \
	cc_bin="$$(command -v "$$cc_prog" 2>/dev/null || true)"; \
	if [ -n "$$cc_bin" ]; then \
		cc_real="$$(readlink -f "$$cc_bin" 2>/dev/null || printf '%s' "$$cc_bin")"; \
		cc_dir="$$(dirname "$$cc_real")"; \
		cc_base="$$(basename "$$cc_real")"; \
		bin_dir="$$(dirname "$$cc_bin")"; \
		defs="$$(${CC} -dM -E -x c /dev/null 2>/dev/null || true)"; \
		cands=""; \
		if printf '%s\n' "$$defs" | grep -q 'define __clang__ '; then \
			if printf '%s\n' "$$cc_base" | grep -q 'clang'; then \
				cands="$$cands $$cc_dir/$$(printf '%s' "$$cc_base" | sed 's/clang/llvm-$(1)/')"; \
			fi; \
			cands="$$cands $$cc_dir/llvm-$(1) $$bin_dir/llvm-$(1) $$(command -v llvm-$(1) 2>/dev/null || true)"; \
		elif printf '%s\n' "$$defs" | grep -q 'define __GNUC__ '; then \
			if printf '%s\n' "$$cc_base" | grep -q 'gcc'; then \
				cands="$$cands $$cc_dir/$$(printf '%s' "$$cc_base" | sed 's/gcc/gcc-$(1)/')"; \
			fi; \
			cands="$$cands $$cc_dir/gcc-$(1) $$bin_dir/gcc-$(1) $$(command -v gcc-$(1) 2>/dev/null || true)"; \
		fi; \
		for c in $$cands; do \
			if [ -n "$$c" ] && [ -x "$$c" ] && "$$c" --version >/dev/null 2>&1; then \
				printf '%s\n' "$$c"; \
				break; \
			fi; \
		done; \
	fi)
endef
ifneq ($(filter default undefined,${cactusArOrigin}),)
	_detectedAr := $(strip $(call _detectCompilerBinutil,ar))
	ifneq (${_detectedAr},)
		AR := ${_detectedAr}
	endif
endif
ifneq ($(filter default undefined,${cactusRanlibOrigin}),)
	_detectedRanlib := $(strip $(call _detectCompilerBinutil,ranlib))
	ifneq (${_detectedRanlib},)
		RANLIB := ${_detectedRanlib}
	endif
endif
endif
export CC
export CXX
export AR
export RANLIB

# Control variable for jemalloc
# Disable on Mac, disable when address sanitizer is active, disable for legacy arch builds
jemalloc = on
ifeq ($(TARGETOS), Darwin)
	jemalloc = off
endif
ifeq (${CGL_DEBUG},ultra)
	jemalloc = off
endif
ifdef CACTUS_LEGACY_ARCH
	jemalloc = off
endif

# Control variable for building lastz with profile-guided optimisation.
# Worth 8-16% on top of the source optimisations in the pinned lastz, most of it
# on the --notransition bucket, where the source changes help least -- the two are
# complementary.  Costs about 30 s of build time and needs no external data: the
# training input is generated by build-tools/lastzPgoTrain.  gcc only; clang wants
# -fprofile-instr-* and an llvm-profdata merge step, which is not implemented here.
# A failure anywhere in the PGO path falls back to a plain lastz build.
lastzPgo = on
ifeq ($(TARGETOS), Darwin)
	lastzPgo = off
endif
ifeq (${CGL_DEBUG},ultra)
	lastzPgo = off
endif
ifdef CACTUS_LEGACY_ARCH
	lastzPgo = off
endif

# Hack to include openmp on os x after "brew install lomp
ifeq ($(TARGETOS), Darwin)
	CFLAGS+= -Xpreprocessor -fopenmp -lomp
else
	CFLAGS+= -fopenmp
endif

# Hack in ARM support
# Toggle on if "arm" is set, or if uname -m returns aarch64
ifeq ($(shell uname -m || true), aarch64)
	arm=1
endif
ifeq ($(shell arch || true), aarch64)
	arm=1
endif
ifeq ($(shell arch || true), arm64)
	arm=1
endif

# Control variable for minipoa, the optional third base aligner in bar.
#
# Off means the submodule is not built, -lminipoa is not linked, and selecting
# <bar baseAligner="minipoa"> aborts with a message saying so.  abpoa and pecan are unaffected,
# so a tree that cannot build minipoa still builds cactus -- which matters because minipoa is a
# young single-maintainer library and nobody who never selects it should be held up by it.
#
# Off on ARM until minipoa's simde/NEON path has been proven there: upstream has no ARM build and
# no CI that would catch a regression in one.
#
# This has to sit BELOW the arm detection above.  make evaluates conditionals as it reads the
# file, so testing `ifdef arm` before those three shell probes assign it left minipoa on for every
# machine that did not pass arm=1 explicitly -- i.e. exactly the ARM machines the detection exists
# to catch.
minipoa = on
ifdef arm
	minipoa = off
endif
# CPU baseline for the code we generate.  A plain "make" is portable.  Opt into a
# machine-specific build, for binaries that will only ever run on the machine that compiled
# them:
#   CACTUS_NATIVE_BUILD=1 make
# or target/tune a specific microarchitecture with shorthands:
#   CACTUS_TUNE=znver4 make          # keeps portable x86-64-v3 ISA, tunes for Zen 4
#   CACTUS_ARCH=znver4 make          # emits Zen 4 instructions (incl. AVX-512BW)
#   CACTUS_ARCH=znver4 CACTUS_TUNE=znver4 make
# or, per-checkout and with no shell state to remember, put any of these in include.local.mk,
# which is included at the top of this file, before the choice below is made.  To pin an exact
# flag string by hand -- this beats all other knobs, since CACTUS_ARCH_FLAGS is taken with ?=
# below:
#   CACTUS_ARCH_FLAGS="-march=x86-64-v3 -mtune=znver3" make
#
# x86-64-v3 rather than the bare -mavx2 this used to be.  That is not a portability change:
# the release has required AVX2 since 2021, and the shipped v3.3.0 cactus_consolidated proves
# it -- simd_abpoa_align_sequence_to_subgraph and paf_write_to_buffer carry unguarded AVX2,
# so it already SIGILLs on anything pre-Haswell.  v3 is exactly that AVX2 baseline plus the
# rest of the same CPU generation (FMA, BMI1/2, LZCNT, MOVBE, F16C), which every AVX2-capable
# CPU has.  Measured: minigraph 1.3% faster, lastz 2.1%, output byte-identical in both.
#
# The psABI level names -march=x86-64-v2/v3/v4 only arrived in gcc 11 and clang 12, and an
# -march value the compiler does not recognise is a hard error rather than a warning, so
# anything older falls back to the bare -mavx2 this baseline replaced.  That matters now that
# portable is what a plain "make" gets: before, x86-64-v3 was reached only by builds we ship,
# which are built on 22.04, whereas the README still names Ubuntu 20.04, whose gcc is 9.  The
# fallback is safe to take silently because it cannot weaken the portability contract -- both
# spellings require AVX2 and nothing newer, so the oldest CPU that can run the result is the
# same either way.  What is lost is the rest of the v3 generation, i.e. the 1-2% above.
# "make arch-flags" prints which one you got.
#
# Deliberately NOT x86-64-v4.  AVX-512 would emit binaries that will not run on the
# Skylake-class machines we develop and test on, and it is worth little anyway: abPOA is the
# only hand-vectorised code in the tree, and doubling its vector width 128->256 bits bought
# 8.8%, so 256->512 would be a few percent at best, before AVX-512 downclocking.
#
# No -mtune here.  -mtune=skylake measured a further 2.7% on minigraph and emits no new
# instructions, so it costs no portability -- but it is a bet on one microarchitecture that
# may go the other way on AMD, which we have not measured.  Set it per-cluster with
# CACTUS_ARCH_FLAGS.
#
# Two baselines.  PORTABLE is the default; NATIVE is opt-in.
#
# PORTABLE, because a development build is not usually run where it was built.  Compiling on a
# cluster head node and running on whatever worker picks up the job is the normal case, and an
# -march=native binary SIGILLs on any worker older than the head node -- which is most of a
# heterogeneous cluster, and a confusing failure to read when it happens.  It is also what the
# README tells a from-source user to type, so what a bare "make" emits has to be the safe
# thing.  NATIVE is for binaries that stay on the machine that built them.
#
# CACTUS_PORTABLE_BUILD=1 forces PORTABLE and beats CACTUS_NATIVE_BUILD, so makeBinRelease and
# the Dockerfile -- which both still set it -- ship the portable baseline even when a developer
# has the native knob exported.  Both are now defence in depth rather than the only barrier --
# a docker build inherits nothing from the shell that started it, and makeBinRelease unsets
# the arch knobs itself -- but what we distribute is worth saying twice, and the portable value
# lives in exactly one place either way and cannot drift.
#
# -march=native is not reliably faster: measured here it gained 4.6% on minigraph and lost
# 5.7% on lastz, the loss isolating to -mtune, which native implies.  So it is worth asking
# for only when the binaries stay put; measure on your own hardware if it matters.
#
# NATIVE is just PORTABLE on ARM: Apple's clang spells it -mcpu=native and rejects
# -march=native.  Same under CACTUS_LEGACY_ARCH, which exists precisely to be portable.  On
# both, CACTUS_NATIVE_BUILD=1 is accepted and changes nothing.
ifdef arm
#	flags to build abpoa
	export armv8 = 1
	export aarch64 = 1
#	flags to include simde abpoa in cactus on ARM
	CACTUS_PORTABLE_ARCH_FLAGS = -march=armv8-a+simd
	CACTUS_NATIVE_ARCH_FLAGS = ${CACTUS_PORTABLE_ARCH_FLAGS}
else ifdef CACTUS_LEGACY_ARCH
	export sse2 = 1
	CACTUS_PORTABLE_ARCH_FLAGS = -msse2
	CACTUS_NATIVE_ARCH_FLAGS = ${CACTUS_PORTABLE_ARCH_FLAGS}
else
#	flags to include simde abpoa in cactus on X86
	archV3 := $(shell ${CC} -march=x86-64-v3 -E -x c /dev/null > /dev/null 2>&1 && echo 1)
	CACTUS_PORTABLE_ARCH_FLAGS = $(if ${archV3},-march=x86-64-v3,-mavx2)
	CACTUS_NATIVE_ARCH_FLAGS = -march=native
endif

# PORTABLE tested first, so it beats the native, CACTUS_ARCH and CACTUS_TUNE knobs: a shipping
# build stays portable however those knobs are set.  An explicit CACTUS_ARCH_FLAGS still wins
# over every branch -- see the ?= below, which is what allows that and so must stay on every
# branch.
#
# The native knob is tested for exactly 1, not with ifdef, which is true of any non-empty
# value: CACTUS_NATIVE_BUILD=0 under ifdef would select native.  The same misparse of
# CACTUS_PORTABLE_BUILD lands on the portable side, which is why that one can stay an ifdef,
# but here it would hand you the dangerous answer for a value that plainly means "no".
# Anything but 1, unset and 0 included, is portable.
ifdef CACTUS_PORTABLE_BUILD
	CACTUS_ARCH_FLAGS ?= ${CACTUS_PORTABLE_ARCH_FLAGS}
else ifneq ($(strip ${CACTUS_ARCH}${CACTUS_TUNE}),)
	CACTUS_ARCH_BASE := $(if $(strip ${CACTUS_ARCH}),-march=$(strip ${CACTUS_ARCH}),$(if $(filter 1,$(strip ${CACTUS_NATIVE_BUILD})),${CACTUS_NATIVE_ARCH_FLAGS},${CACTUS_PORTABLE_ARCH_FLAGS}))
	CACTUS_TUNE_FLAG := $(if $(strip ${CACTUS_TUNE}), -mtune=$(strip ${CACTUS_TUNE}))
	CACTUS_ARCH_FLAGS ?= ${CACTUS_ARCH_BASE}${CACTUS_TUNE_FLAG}
else ifeq ($(strip ${CACTUS_NATIVE_BUILD}),1)
	CACTUS_ARCH_FLAGS ?= ${CACTUS_NATIVE_ARCH_FLAGS}
else
	CACTUS_ARCH_FLAGS ?= ${CACTUS_PORTABLE_ARCH_FLAGS}
endif

# Auto-select AVX-512BW vs AVX2 for abPOA and minipoa on x86_64 from the resolved
# CACTUS_ARCH_FLAGS (unless the caller already pinned one of the SIMD env vars).
ifndef arm
ifndef CACTUS_LEGACY_ARCH
ifeq ($(strip ${avx512bw}${avx512f}${avx2}${sse41}${sse2}),)
	hasAvx512bw := $(shell ${CC} ${CACTUS_ARCH_FLAGS} -dM -E -x c /dev/null 2>/dev/null | grep -q 'define __AVX512BW__ ' && echo 1)
	ifeq (${hasAvx512bw},1)
		export avx512bw = 1
	else
		export avx2 = 1
	endif
endif
endif
endif

# Optional Link-Time Optimisation (LTO), off by default to keep development links fast:
#   CACTUS_LTO=1 make -j 8           # auto: -flto=auto on GCC (uses Make jobserver), -flto=thin on Clang
#   CACTUS_LTO=thin make -j 8        # explicit mode or thread count (-flto=<val>)
# Disabled automatically when CGL_DEBUG is active unless CACTUS_LTO_FLAGS is set directly.
ifeq (${CGL_DEBUG},)
ifneq ($(filter-out 0 off no false,$(strip ${CACTUS_LTO})),)
ifeq ($(filter 1 on yes true auto,$(strip ${CACTUS_LTO})),)
	CACTUS_LTO_FLAGS ?= -flto=$(strip ${CACTUS_LTO})
else
	_ltoFlag := $(shell ${CC} -flto=auto -E -x c /dev/null >/dev/null 2>&1 && echo -flto=auto || (${CC} -flto=thin -E -x c /dev/null >/dev/null 2>&1 && echo -flto=thin || echo -flto))
	CACTUS_LTO_FLAGS ?= ${_ltoFlag}
endif
endif
endif
CACTUS_OPT_FLAGS = $(strip ${CACTUS_ARCH_FLAGS} ${CACTUS_LTO_FLAGS})

# Both, deliberately.  Until now only CFLAGS carried an arch flag, so Red, hal's C++ and
# cactus2hal were built at the plain x86-64 baseline -- confirmed against the shipped
# binaries, where Red's only AVX2 is glibc's runtime-dispatched strcasecmp, never its own
# code.  They are the components with the most headroom here, having had none at all.
CFLAGS   += ${CACTUS_OPT_FLAGS}
CXXFLAGS += ${CACTUS_OPT_FLAGS}
_ltoOptLevel = $(if ${CGL_DEBUG},,-O3 )
ifneq ($(strip ${CACTUS_LTO_FLAGS}),)
LDFLAGS  += ${_ltoOptLevel}${CACTUS_OPT_FLAGS}
endif

# ...but only for what this makefile compiles itself.  CFLAGS and CXXFLAGS are ordinary make
# variables here, not exported, so "cd submodules/x && ${MAKE}" starts a make that re-derives
# them from sonLib's include.mk and sees no arch flag at all.  Only the release build ever
# propagated them, by way of the "static:" target putting them in the environment -- so in a
# plain build sonLib, cPecan, pinchesAndCacti, matchingAndOrdering, paffy, lastz, hal and
# cactus2hal were all still at the bare baseline, which is most of the tree.
#
# Prefix a sub-make with ${archEnv} to hand them over.  Every submodule we do this for appends
# with +=, so its own -O3 and include paths survive; the arch flags simply land in front.
# Deliberately not "export CFLAGS": that would also push --pedantic, -D__AVX2__ -DUSE_SIMDE
# and our libxml2 include path into every submodule, and abPOA already has to filter
# --pedantic back out.  This hands over the baseline and nothing else.
archLtoLd = $(if $(strip ${CACTUS_LTO_FLAGS}), LDFLAGS="$${LDFLAGS} ${_ltoOptLevel}${CACTUS_OPT_FLAGS}")
archEnv = CFLAGS="$${CFLAGS} ${CACTUS_OPT_FLAGS}" CXXFLAGS="$${CXXFLAGS} ${CACTUS_OPT_FLAGS}"${archLtoLd}

# ...but CFLAGS specifically must not be handed to a submodule that recursively builds bundled
# third-party C.  Doing so makes CFLAGS environment-origin, and make then exports it onward
# from that submodule's own make, carrying sonLib's -Werror --pedantic down into code that has
# never compiled clean under them: sonLib/quicktree, sonLib/cutest, cPecan/lastz and
# matchingAndOrdering/matchGraph are all in that position, and CGL_DEBUG=ultra then fails on
# unrelated fscanf and format warnings -- which is how CI broke.  paffy is in the same
# position at one remove: it builds its own nested sonLib, quicktree and all.  (pinchesAndCacti
# used to be on this list for its threeEdgeConnected, but that is gone, so it takes ${archEnv}.)
#
# Hand the baseline to those three, and to paffy, through CC instead.  A command-line
# override reaches the nested makes through MAKEFLAGS just as effectively, but carries
# nothing but the arch flag.  Not CXX, which would clobber sonLib's own clang++/g++ selection.
archEnvExt = CXXFLAGS="$${CXXFLAGS} ${CACTUS_OPT_FLAGS}"${archLtoLd}
archCC = CC="$${CC:-cc} ${CACTUS_OPT_FLAGS}"

# flags needed to include simde abpoa in cactus on any architecture
ifdef CACTUS_LEGACY_ARCH
	CFLAGS+= -D__SSE2__ -DUSE_SIMDE -DSIMDE_ENABLE_NATIVE_ALIASES
else
	CFLAGS+= -D__AVX2__ -DUSE_SIMDE -DSIMDE_ENABLE_NATIVE_ALIASES
endif

dataSetsPath=/Users/benedictpaten/Dropbox/Documents/work/myPapers/genomeCactusPaper/dataSets

inclDirs = hal/inc api/inc setup/inc bar/inc caf/inc paf/inc hal/inc reference/inc pipeline/inc submodules/sonLib/C/inc \
	blastLib submodules/sonLib/externalTools/cutest submodules/pinchesAndCacti/inc \
	submodules/matchingAndOrdering/inc submodules/cPecan/inc

CPPFLAGS += ${inclDirs:%=-I${rootPath}/%} -I${LIBDIR} -I${rootPath}/include

# libraries can't be added until they are build, so add as to LDLIBS until needed
cactusLibs = ${LIBDIR}/stCaf.a ${LIBDIR}/stReference.a ${LIBDIR}/cactusBarLib.a ${LIBDIR}/cactusLib.a
sonLibLibs = ${sonLibDir}/sonLib.a ${sonLibDir}/cuTest.a

# Add jemalloc if enabled.  Prefer a system/module jemalloc discovered via pkg-config
# (e.g. libjemalloc-dev in containers or an HPC module) unless building static binaries
# (-static in CFLAGS/LDFLAGS/LIBS, CACTUS_STATIC_LINK_FLAGS, or static/check-static targets)
# or CACTUS_BUILD_JEMALLOC=1 is explicitly requested.
ifeq ($(jemalloc),on)
ifeq ($(strip ${CACTUS_BUILD_JEMALLOC}${CACTUS_STATIC_LINK_FLAGS}$(findstring -static,${CFLAGS} ${LDFLAGS} ${LIBS})$(filter static check-static,${MAKECMDGOALS})),)
	sysJemallocLibs := $(shell pkg-config --libs jemalloc 2>/dev/null)
endif
ifneq (${sysJemallocLibs},)
	jemallocSystem = 1
	jemallocLib = ${sysJemallocLibs} -lm
	jemallocDepends =
	jemallocSubLibs = ${jemallocLib}
else
	jemallocLib = -ljemalloc -lm
	jemallocDepends = ${LIBDIR}/libjemalloc.a
	jemallocSubLibs = -L$(abspath ${LIBDIR}) ${jemallocLib}
endif
endif

# note: the CACTUS_STATIC_LINK_FLAGS below can generally be empty -- it's used by the static builder script only
# -lminipoa sits next to -labpoa, i.e. ahead of -lz: ld resolves archives left to right and
# libminipoa.a has undefined references into zlib (its kseq reader and klib's err_* wrappers are
# linked in regardless of whether we call them).  Putting it after -lz fails the static release
# link, and fails the ordinary one too wherever --as-needed is the default.
ifeq ($(minipoa),on)
	minipoaLib = -lminipoa
	minipoaDepends = ${LIBDIR}/libminipoa.a
	CFLAGS += -DHAVE_MINIPOA
endif
LDLIBS += ${cactusLibs} ${sonLibLibs} ${LIBS} -L${rootPath}/lib -Wl,-rpath,${rootPath}/lib -labpoa ${minipoaLib} ${jemallocLib} -lz -lbz2 -lpthread -lm -lstdc++ -lm -lxml2 ${CACTUS_STATIC_LINK_FLAGS}
LIBDEPENDS = ${sonLibDir}/sonLib.a ${sonLibDir}/cuTest.a ${jemallocDepends}

# Shared per-file compilation rule with automatic header dependency tracking.
OBJDIR ?= objs
DEPFLAGS = -MMD -MP

${OBJDIR}/%.o: %.c
	@mkdir -p $(dir $@)
	${CC} ${CPPFLAGS} ${CFLAGS} ${DEPFLAGS} -c $< -o $@
