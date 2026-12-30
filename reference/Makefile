rootPath = ..
include ${rootPath}/include.mk

CPPFLAGS += -I${LIBDIR}
CFLAGS += ${hiredisIncl}

libSources = $(wildcard impl/*.c)
libObjs = $(libSources:%.c=${OBJDIR}/%.o)
testSources = $(wildcard tests/*.c)
testObjs = $(testSources:%.c=${OBJDIR}/%.o)

commonReferenceLibs = ${sonLibDir}/matchingAndOrdering.a ${LIBDIR}/cactusLib.a
stReferenceDependencies = ${commonReferenceLibs} ${LIBDEPENDS}
stReferenceLibs = ${commonReferenceLibs} ${LDLIBS}

.PHONY: all all_libs all_progs clean
all: all_libs all_progs
all_libs: ${LIBDIR}/stReference.a
all_progs: all_libs ${BINDIR}/referenceTests

${BINDIR}/referenceTests: ${testObjs} ${LIBDIR}/stReference.a ${stReferenceDependencies}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ ${testObjs} ${LIBDIR}/stReference.a ${stReferenceLibs}

${LIBDIR}/stReference.a: ${libObjs} ${stReferenceDependencies}
	rm -f $@
	${AR} rc $@ ${libObjs}
	${RANLIB} $@

clean:
	rm -rf ${OBJDIR} *.o
	rm -f ${LIBDIR}/stReference.a ${BINDIR}/referenceTests

-include $(libObjs:.o=.d) $(testObjs:.o=.d)

