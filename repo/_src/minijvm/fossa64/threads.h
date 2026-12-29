/* SPDX-License-Identifier: MIT */
#ifndef FOSSA64_THREADS_H
#define FOSSA64_THREADS_H
/* Periodic Java backedge polling; explicit Thread.yield and waits stay eager. */
void minijvm_cooperative_yield(void);
#endif
