rootPath = ..
include ${rootPath}/include.mk

libSources = $(wildcard impl/*.c)
libObjs = $(libSources:%.c=${OBJDIR}/%.o)
libTests = tests/adjacencySequencesTest.c tests/allTests.c tests/endAlignerTest.c tests/flowerAlignerTest.c tests/rescueTest.c tests/poaBarTest.c
testObjs = $(libTests:%.c=${OBJDIR}/%.o)
libRunEndAlignment = tests/runEndAlignment.c

commonBarLibs = ${LIBDIR}/stCaf.a ${LIBDIR}/stPaf.a ${sonLibDir}/stPinchesAndCacti.a ${LIBDIR}/cactusLib.a ${sonLibDir}/cPecanLib.a
# abPOA and minipoa are only used from here, so they go here and not in LIBDEPENDS.  What links
# bar's code is what needs relinking, and that all depends on cactusBarLib.a.  The headers are
# what the submodules publish to include/, which poaBarAligner.c compiles against, and simde is
# there through abpoa.h.  The whole simde directory is copied whenever any of it changes, so the
# directory stands for its headers.
stBarDependencies = ${commonBarLibs} ${LIBDEPENDS} ${LIBDIR}/libabpoa.a ${minipoaDepends} $(wildcard ${INCLDIR}/*.h ${INCLDIR}/simde)
LDLIBS += ${commonBarLibs} ${sonLibDir}/sonLib.a ${databaseLibs} -lm
# simde (included via abPOA) doesn't compile with --Werror --pedantic
CFLAGS:=$(filter-out --pedantic,$(CFLAGS))
# the -Wno-unused-function is required to include abpoa.h with CGL_DEBUG defined
${libObjs}: CFLAGS += -Wno-unused-function
${testObjs}: CFLAGS += -Wno-error

.PHONY: all all_libs all_progs clean
all: all_libs all_progs
all_libs: ${LIBDIR}/cactusBarLib.a
all_progs: all_libs ${BINDIR}/cactus_barTests

clean:
	rm -rf ${OBJDIR}
	rm -f ${BINDIR}/cactus_barTests ${LIBDIR}/cactusBarLib.a *.o

${BINDIR}/cactus_barTests: ${testObjs} ${LIBDIR}/cactusBarLib.a ${stBarDependencies}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -Wno-error -o $@ ${testObjs} ${LIBDIR}/cactusBarLib.a ${LDLIBS}

${LIBDIR}/cactusBarLib.a: ${libObjs} ${stBarDependencies}
	rm -f $@
	${AR} rc $@ ${libObjs}
	${RANLIB} $@

-include $(libObjs:.o=.d) $(testObjs:.o=.d)
