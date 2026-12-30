rootPath = ../..
include ${rootPath}/include.mk

CFLAGS += ${hiredisIncl}

progObjs = ${OBJDIR}/cactus_covered_intervals.o

.PHONY: all clean
all: ${BINDIR}/cactus_fasta_fragments.py ${BINDIR}/cactus_fasta_softmask_intervals.py ${BINDIR}/cactus_covered_intervals

${BINDIR}/cactus_covered_intervals: ${OBJDIR}/cactus_covered_intervals.o ${LIBDEPENDS}
	${CC} ${CPPFLAGS} ${CFLAGS} ${LDFLAGS} -o $@ $< ${LDLIBS}

${BINDIR}/cactus_fasta_fragments.py: cactus_fasta_fragments.py
	cp cactus_fasta_fragments.py ${BINDIR}/cactus_fasta_fragments.py
	chmod +x ${BINDIR}/cactus_fasta_fragments.py

${BINDIR}/cactus_fasta_softmask_intervals.py: cactus_fasta_softmask_intervals.py
	cp cactus_fasta_softmask_intervals.py ${BINDIR}/cactus_fasta_softmask_intervals.py
	chmod +x ${BINDIR}/cactus_fasta_softmask_intervals.py

clean:
	rm -rf ${OBJDIR} *.o
	rm -f ${BINDIR}/cactus_lastzRepeatMask.py ${BINDIR}/cactus_fasta_fragments.py ${BINDIR}/cactus_fasta_softmask_intervals.py ${BINDIR}/cactus_covered_intervals

-include $(progObjs:.o=.d)
