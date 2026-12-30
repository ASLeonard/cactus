rootPath = ..
include ${rootPath}/include.mk

libSources = $(wildcard impl/*.c)
libObjs = $(libSources:%.c=${OBJDIR}/%.o)
testSources = $(wildcard tests/*.c)
testObjs = $(testSources:%.c=${OBJDIR}/%.o)

commonCafLibs = ${sonLibDir}/stPinchesAndCacti.a ${LIBDIR}/cactusLib.a ${LIBDIR}/stPaf.a
stCafDependencies = ${commonCafLibs} ${LIBDEPENDS}
stCafLibs = ${commonCafLibs} ${LDLIBS}

.PHONY: all all_libs all_progs clean
all: all_libs all_progs
all_libs: ${LIBDIR}/stCaf.a
all_progs: all_libs ${BINDIR}/stCafTests

${LIBDIR}/stCaf.a: ${libObjs} ${stCafDependencies}
	rm -f $@
	${AR} rc $@ ${libObjs}
	${RANLIB} $@

${BINDIR}/stCafTests: ${testObjs} ${LIBDIR}/stCaf.a ${stCafDependencies}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ ${testObjs} ${LIBDIR}/stCaf.a ${stCafLibs}

clean:
	rm -rf ${OBJDIR} *.o
	rm -f ${LIBDIR}/stCaf.a ${BINDIR}/stCafTests

-include $(libObjs:.o=.d) $(testObjs:.o=.d)

