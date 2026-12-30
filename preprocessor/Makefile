rootPath = ..
include ${rootPath}/include.mk

CFLAGS += ${hiredisIncl}

progNames = cactus_analyseAssembly cactus_softmask2hardmask cactus_sanitizeFastaHeaders cactus_redPrefilter
progObjs = $(progNames:%=${OBJDIR}/%.o)

.PHONY: all all_libs all_progs clean lastzRepeatMasking.all lastzRepeatMasking.clean
all: all_libs all_progs
all_libs:
all_progs: all_libs ${progNames:%=${BINDIR}/%} ${BINDIR}/cactus_makeAlphaNumericHeaders.py ${BINDIR}/cactus_filterSmallFastaSequences.py lastzRepeatMasking.all

lastzRepeatMasking.all:
	${MAKE} -C lastzRepeatMasking all

lastzRepeatMasking.clean:
	${MAKE} -C lastzRepeatMasking clean

${BINDIR}/cactus_filterSmallFastaSequences.py: cactus_filterSmallFastaSequences.py
	cp cactus_filterSmallFastaSequences.py ${BINDIR}/cactus_filterSmallFastaSequences.py
	chmod +x ${BINDIR}/cactus_filterSmallFastaSequences.py

${BINDIR}/cactus_makeAlphaNumericHeaders.py: cactus_makeAlphaNumericHeaders.py
	cp cactus_makeAlphaNumericHeaders.py ${BINDIR}/cactus_makeAlphaNumericHeaders.py
	chmod +x ${BINDIR}/cactus_makeAlphaNumericHeaders.py

${progNames:%=${BINDIR}/%}: ${BINDIR}/%: ${OBJDIR}/%.o ${LIBDEPENDS} ${LIBDIR}/cactusLib.a
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ $< ${LIBDIR}/cactusLib.a ${LDLIBS}

clean: lastzRepeatMasking.clean
	rm -rf ${OBJDIR} *.o
	rm -f ${progNames:%=${BINDIR}/%} ${BINDIR}/cactus_makeAlphaNumericHeaders.py ${BINDIR}/cactus_filterSmallFastaSequences.py

-include $(progObjs:.o=.d)
