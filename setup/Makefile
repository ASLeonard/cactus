rootPath = ..
include ${rootPath}/include.mk

libSources = $(wildcard impl/*.c)
libObjs = $(libSources:%.c=${OBJDIR}/%.o)

CPPFLAGS += -Iinc -I${LIBDIR}
CFLAGS += ${hiredisIncl}

.PHONY: all all_libs all_progs clean
all: all_libs
all_progs: all_libs
all_libs: ${LIBDIR}/stCactusSetup.a

${LIBDIR}/stCactusSetup.a: ${libObjs} ${LIBDIR}/cactusLib.a ${sonLibDir}/sonLib.a
	rm -f $@
	${AR} rc $@ ${libObjs}
	${RANLIB} $@

clean:
	rm -rf ${OBJDIR} *.o
	rm -f ${LIBDIR}/stCactusSetup.a

-include $(libObjs:.o=.d)
