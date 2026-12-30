rootPath = ..
include ${rootPath}/include.mk

libSources = $(wildcard impl/*.c)
libObjs = $(libSources:%.c=${OBJDIR}/%.o)
testSources = $(wildcard tests/*.c)
testObjs = $(testSources:%.c=${OBJDIR}/%.o)

commonHalLibs = ${LIBDIR}/stReference.a ${LIBDIR}/cactusLib.a
stHalDependencies = ${commonHalLibs} ${LIBDEPENDS}

LDLIBS := ${commonHalLibs} ${LDLIBS}
${testObjs}: CFLAGS += -Wno-error

.PHONY: all all_libs all_progs clean
all: all_libs all_progs
all_libs: ${LIBDIR}/stCactusToHal.a
all_progs: all_libs ${BINDIR}/cactus_halGeneratorTests

clean:
	rm -rf ${OBJDIR} *.o
	rm -f ${LIBDIR}/stCactusToHal.a ${BINDIR}/cactus_halGeneratorTests

${BINDIR}/cactus_halGeneratorTests: ${testObjs} ${LIBDIR}/stCactusToHal.a ${stHalDependencies}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -Wno-error -o $@ ${testObjs} ${LIBDIR}/stCactusToHal.a ${LDLIBS}

${LIBDIR}/stCactusToHal.a: ${libObjs} ${stHalDependencies}
	rm -f $@
	${AR} rc $@ ${libObjs}
	${RANLIB} $@

-include $(libObjs:.o=.d) $(testObjs:.o=.d)