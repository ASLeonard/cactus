rootPath = ..
include ${rootPath}/include.mk

libSources = $(wildcard impl/cactus*.c)
libObjs = $(libSources:%.c=${OBJDIR}/%.o)
testSources = tests/allTests.c $(wildcard tests/cactus*.c)
testObjs = $(testSources:%.c=${OBJDIR}/%.o)

CPPFLAGS += -Itests -Iinc -Iimpl -I${LIBDIR}

.PHONY: all all_libs all_progs clean
all: all_libs all_progs
all_libs: ${LIBDIR}/cactusLib.a
all_progs: all_libs ${BINDIR}/cactusAPITests

clean:
	rm -rf ${OBJDIR}
	rm -f ${LIBDIR}/cactusLib.a ${LIBDIR}/cactus*.h ${BINDIR}/cactusAPITests *.o

${LIBDIR}/cactusLib.a: ${libObjs} ${sonLibDir}/sonLib.a
	rm -f $@
	${AR} rc $@ ${libObjs}
	${RANLIB} $@

${BINDIR}/cactusAPITests: ${testObjs} ${LIBDIR}/cactusLib.a ${LIBDEPENDS}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ ${testObjs} ${LIBDIR}/cactusLib.a ${LDLIBS}

-include $(libObjs:.o=.d) $(testObjs:.o=.d)
