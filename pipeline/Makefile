rootPath = ..
include ${rootPath}/include.mk

testSources = $(wildcard tests/*.c)
testObjs = $(testSources:%.c=${OBJDIR}/%.o)
libSources = $(wildcard impl/*.c)
progSources = cactus_consolidated.c ${libSources}
progObjs = $(progSources:%.c=${OBJDIR}/%.o)

commonCafLibs = ${LIBDIR}/stCactusToHal.a ${LIBDIR}/stReference.a ${LIBDIR}/cactusBarLib.a ${LIBDIR}/stCaf.a ${LIBDIR}/stCactusSetup.a ${sonLibDir}/stPinchesAndCacti.a ${sonLibDir}/matchingAndOrdering.a ${sonLibDir}/cPecanLib.a ${LIBDIR}/cactusLib.a ${LIBDIR}/stPaf.a
# simde (included via abPOA) doesn't compile with --Werror --pedantic
CFLAGS:=$(filter-out --pedantic,$(CFLAGS))
# the -Wno-unused-function is required to include abpoa.h with CGL_DEBUG defined
${progObjs}: CFLAGS += -Wno-unused-function

.PHONY: all all_libs all_progs clean
all: all_libs all_progs
all_libs:
all_progs: all_libs ${BINDIR}/stPipelineTests ${BINDIR}/cactus_consolidated ${BINDIR}/docker_test_script

${BINDIR}/stPipelineTests: ${testObjs} ${LIBDIR}/cactusLib.a ${LIBDEPENDS}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ ${testObjs} ${LIBDIR}/cactusLib.a ${LDLIBS}

${BINDIR}/cactus_consolidated: ${progObjs} ${LIBDEPENDS} ${commonCafLibs}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ ${progObjs} ${commonCafLibs} ${LDLIBS}

${BINDIR}/docker_test_script: docker_test_script.py
	cp docker_test_script.py ${BINDIR}/docker_test_script
	chmod +x ${BINDIR}/docker_test_script

clean:
	rm -rf ${OBJDIR} *.o
	rm -f ${BINDIR}/cactus_workflow.py ${BINDIR}/stPipelineTests ${BINDIR}/cactus_consolidated ${BINDIR}/docker_test_script

-include $(testObjs:.o=.d) $(progObjs:.o=.d)
