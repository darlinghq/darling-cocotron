/* Copyright (C) 2027 Lubos Dolezel */

// The order in which the work of a document runs: a document has one queue for
// its activities and another one for the access to its file, which never wait
// for each other.
//
// A piece of work lasts until its completion function was called and its
// callback has returned. What a thread waits for can need the main thread, and
// the main thread can be the one that waits. So whatever a queue runs on the
// main thread goes through the list of main tasks below, which is emptied
// either by the run loop or by a main thread that waits.
//
// This file has no Objective-C in it, so that it can be tested on its own:
// tests/appkit-document-work-queue.c

#ifndef NSDOCUMENT_WORK_QUEUE_H
#define NSDOCUMENT_WORK_QUEUE_H

#include <pthread.h>
#include <stdbool.h>
#include <stddef.h>

typedef struct DocumentMainTask {
    struct DocumentMainTask *next;
    void (*run)(struct DocumentMainTask *task);
} DocumentMainTask;

typedef struct DocumentWorkQueue {
    struct DocumentWork *first;
    struct DocumentWork *last;
    unsigned active;
} DocumentWorkQueue;

typedef struct DocumentWork {
    DocumentMainTask task;
    struct DocumentWork *next;
    DocumentWorkQueue *queue;
    void (*run)(struct DocumentWork *work);
    void (*dispose)(struct DocumentWork *work);
    bool waited;
    bool started;
    bool complete;
    bool returned;
} DocumentWork;

typedef enum {
    // Runs now, beside whatever the queue is running.
    DocumentWorkJoins,
    // Runs on this thread, which waits for its turn.
    DocumentWorkWaits,
    // Runs later, on the main thread, also if nothing else is running.
    DocumentWorkFollows,
} DocumentWorkMode;

// Which queues the callbacks on this thread's stack belong to.
typedef struct DocumentWorkScope {
    const void *owner;
    struct DocumentWorkScope *parent;
} DocumentWorkScope;

// One lock and one condition for every document: nothing runs under the lock,
// and a waiting main thread has to notice the tasks of all of them.
static pthread_mutex_t documentWorkLock = PTHREAD_MUTEX_INITIALIZER;
static pthread_cond_t documentWorkChanged = PTHREAD_COND_INITIALIZER;
static DocumentMainTask *documentMainTaskFirst;
static DocumentMainTask *documentMainTaskLast;
static pthread_key_t documentWorkScopeKey;
static pthread_once_t documentWorkScopeOnce = PTHREAD_ONCE_INIT;

// Provided by the includer.
static bool documentWorkOnMainThread(void);
// Has the run loop of the main thread call documentMainTaskRunNext() once.
static void documentWorkWakeMainThread(void);

static inline void documentWorkMakeScopeKey(void) {
    pthread_key_create(&documentWorkScopeKey, NULL);
}

static inline void documentWorkEnter(DocumentWorkScope *scope, const void *owner) {
    pthread_once(&documentWorkScopeOnce, documentWorkMakeScopeKey);
    scope->owner = owner;
    scope->parent = pthread_getspecific(documentWorkScopeKey);
    pthread_setspecific(documentWorkScopeKey, scope);
}

static inline void documentWorkLeave(DocumentWorkScope *scope) {
    pthread_setspecific(documentWorkScopeKey, scope->parent);
}

static inline bool documentWorkIsInside(const void *owner) {
    pthread_once(&documentWorkScopeOnce, documentWorkMakeScopeKey);
    for (DocumentWorkScope *scope = pthread_getspecific(documentWorkScopeKey);
         scope != NULL; scope = scope->parent) {
        if (scope->owner == owner)
            return true;
    }
    return false;
}

static inline void documentMainTaskAppendLocked(DocumentMainTask *task) {
    task->next = NULL;
    if (documentMainTaskLast != NULL)
        documentMainTaskLast->next = task;
    else
        documentMainTaskFirst = task;
    documentMainTaskLast = task;
    pthread_cond_broadcast(&documentWorkChanged);
}

static inline void documentMainTaskAdd(DocumentMainTask *task) {
    pthread_mutex_lock(&documentWorkLock);
    documentMainTaskAppendLocked(task);
    pthread_mutex_unlock(&documentWorkLock);
    documentWorkWakeMainThread();
}

static inline DocumentMainTask *documentMainTaskTakeLocked(void) {
    DocumentMainTask *task = documentMainTaskFirst;
    if (task != NULL) {
        documentMainTaskFirst = task->next;
        if (documentMainTaskFirst == NULL)
            documentMainTaskLast = NULL;
    }
    return task;
}

// Only on the main thread. A task that a waiting main thread has run already
// leaves its wakeup with nothing to do.
static inline void documentMainTaskRunNext(void) {
    pthread_mutex_lock(&documentWorkLock);
    DocumentMainTask *task = documentMainTaskTakeLocked();
    pthread_mutex_unlock(&documentWorkLock);
    if (task != NULL)
        task->run(task);
}

// Waits until the flag is set, which happens under the lock.
static inline void documentWorkWaitFor(const bool *flag) {
    bool mainThread = documentWorkOnMainThread();

    pthread_mutex_lock(&documentWorkLock);
    while (!*flag) {
        DocumentMainTask *task = mainThread ? documentMainTaskTakeLocked() : NULL;
        if (task != NULL) {
            pthread_mutex_unlock(&documentWorkLock);
            task->run(task);
            pthread_mutex_lock(&documentWorkLock);
        } else {
            pthread_cond_wait(&documentWorkChanged, &documentWorkLock);
        }
    }
    pthread_mutex_unlock(&documentWorkLock);
}

static inline void documentWorkSetFlag(bool *flag) {
    pthread_mutex_lock(&documentWorkLock);
    *flag = true;
    pthread_cond_broadcast(&documentWorkChanged);
    pthread_mutex_unlock(&documentWorkLock);
}

static inline void documentWorkRunTask(DocumentMainTask *task) {
    DocumentWork *work = (DocumentWork *) task;
    work->run(work);
}

static inline void documentWorkSubmit(DocumentWorkQueue *queue, DocumentWork *work, DocumentWorkMode mode) {
    work->queue = queue;
    work->next = NULL;
    work->task.run = documentWorkRunTask;
    work->waited = mode == DocumentWorkJoins || mode == DocumentWorkWaits;
    work->started = work->complete = work->returned = false;

    bool wake = false;
    pthread_mutex_lock(&documentWorkLock);
    if (mode == DocumentWorkJoins || queue->active == 0) {
        queue->active++;
        work->started = true;
        if (mode == DocumentWorkFollows) {
            documentMainTaskAppendLocked(&work->task);
            wake = true;
        }
    } else {
        if (queue->last != NULL)
            queue->last->next = work;
        else
            queue->first = work;
        queue->last = work;
    }
    bool run = work->started && !wake;
    pthread_mutex_unlock(&documentWorkLock);

    if (wake)
        documentWorkWakeMainThread();
    if (mode == DocumentWorkWaits && !run) {
        documentWorkWaitFor(&work->started);
        run = true;
    }
    if (run)
        work->run(work);
}

// Called once when the callback returns, and whenever the completion function
// is called, where only the first time counts.
static inline void documentWorkFinish(DocumentWork *work, bool completion) {
    DocumentWorkQueue *queue = work->queue;
    bool wake = false;

    pthread_mutex_lock(&documentWorkLock);
    bool finished = work->complete && work->returned;
    if (completion)
        work->complete = true;
    else
        work->returned = true;
    bool release = !finished && work->complete && work->returned;
    if (release && --queue->active == 0 && queue->first != NULL) {
        DocumentWork *next = queue->first;
        queue->first = next->next;
        if (queue->first == NULL)
            queue->last = NULL;
        queue->active++;
        next->started = true;
        if (next->waited) {
            pthread_cond_broadcast(&documentWorkChanged);
        } else {
            documentMainTaskAppendLocked(&next->task);
            wake = true;
        }
    }
    pthread_mutex_unlock(&documentWorkLock);

    if (wake)
        documentWorkWakeMainThread();
    if (release)
        work->dispose(work);
}

#endif
