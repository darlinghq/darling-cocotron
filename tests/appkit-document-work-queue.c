// Copyright (C) 2027 Lubos Dolezel
// Test of the order in which the work of a document runs (AppKit/NSDocumentWorkQueue.h). It needs
// neither AppKit nor macOS:
//   clang -fsanitize=thread -pthread tests/appkit-document-work-queue.c && ./a.out
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include "../AppKit/NSDocumentWorkQueue.h"

static pthread_t mainThread;
static int wakeups; // under documentWorkLock

static bool documentWorkOnMainThread(void) {
    return pthread_equal(pthread_self(), mainThread);
}

static void documentWorkWakeMainThread(void) {
    pthread_mutex_lock(&documentWorkLock);
    wakeups++;
    pthread_mutex_unlock(&documentWorkLock);
}

static int failures;
#define CHECK(cond) do { if (!(cond)) { fprintf(stderr, "FAIL line %d: %s\n", __LINE__, #cond); failures++; } } while (0)

// Stands for the run loop: as many runs as there were wakeups.
static void runLoop(void) {
    for (;;) {
        pthread_mutex_lock(&documentWorkLock);
        bool any = wakeups > 0;
        if (any)
            wakeups--;
        pthread_mutex_unlock(&documentWorkLock);
        if (!any)
            return;
        documentMainTaskRunNext();
    }
}

static char order[64];
static int disposed;

typedef struct Item {
    DocumentWork work;
    char name;
    bool completes;
    void (*inside)(void);
} Item;

static void run(DocumentWork *work) {
    Item *item = (Item *) work;
    DocumentWorkScope scope;
    documentWorkEnter(&scope, work->queue);
    strncat(order, &item->name, 1);
    if (item->inside)
        item->inside();
    documentWorkLeave(&scope);
    if (item->completes)
        documentWorkFinish(work, true);
    documentWorkFinish(work, false);
}

static void dispose(DocumentWork *work) {
    __atomic_add_fetch(&disposed, 1, __ATOMIC_SEQ_CST);
}

static Item item(char name, bool completes) {
    Item result = { .name = name, .completes = completes };
    result.work.run = run;
    result.work.dispose = dispose;
    return result;
}

static void reset(void) {
    runLoop();
    order[0] = 0;
    disposed = 0;
}

static DocumentWorkQueue one, two;

static void *finishLater(void *work) {
    usleep(50000);
    documentWorkFinish(work, true);
    return NULL;
}

typedef struct {
    DocumentMainTask task;
    DocumentWork *work;
} FinishTask;

static void finishTask(DocumentMainTask *task) {
    strcat(order, "m");
    documentWorkFinish(((FinishTask *) task)->work, true);
}

static void *finishOnMainThread(void *task) {
    usleep(50000);
    documentMainTaskAdd(task);
    return NULL;
}

static Item nested;
static void enterNested(void) {
    CHECK(documentWorkIsInside(&one));
    CHECK(!documentWorkIsInside(&two));
    documentWorkSubmit(&one, &nested.work, DocumentWorkJoins);
}

static int counter; // protected by the queue only
static void count(DocumentWork *work) {
    counter++;
    documentWorkFinish(work, true);
    documentWorkFinish(work, false);
}
static void *hammerCounter(void *unused) {
    for (int i = 0; i < 2000; i++) {
        DocumentWork work = { .run = count, .dispose = dispose };
        documentWorkSubmit(&two, &work, DocumentWorkWaits);
    }
    return NULL;
}

int main(void) {
    mainThread = pthread_self();
    pthread_t thread;

    // First in, first out; what is queued runs from the run loop, one after the other.
    Item a = item('a', false), b = item('b', true), c = item('c', true);
    documentWorkSubmit(&one, &a.work, DocumentWorkFollows);
    documentWorkSubmit(&one, &b.work, DocumentWorkFollows);
    documentWorkSubmit(&one, &c.work, DocumentWorkFollows);
    runLoop();
    CHECK(!strcmp(order, "a") && disposed == 0);
    documentWorkFinish(&a.work, true);
    CHECK(!strcmp(order, "a") && disposed == 1);
    documentWorkFinish(&a.work, true); // a second call means nothing
    runLoop();
    CHECK(!strcmp(order, "abc") && disposed == 3 && one.active == 0);

    // The queues do not wait for each other.
    reset();
    a = item('a', false), b = item('b', true);
    documentWorkSubmit(&one, &a.work, DocumentWorkWaits);
    documentWorkSubmit(&two, &b.work, DocumentWorkWaits);
    CHECK(!strcmp(order, "ab"));
    documentWorkFinish(&a.work, true);

    // The main thread waits for another thread.
    reset();
    a = item('a', false), b = item('b', true);
    documentWorkSubmit(&one, &a.work, DocumentWorkWaits);
    pthread_create(&thread, NULL, finishLater, &a.work);
    documentWorkSubmit(&one, &b.work, DocumentWorkWaits);
    CHECK(!strcmp(order, "ab"));
    pthread_join(thread, NULL);

    // What the main thread waits for needs the main thread; its wakeup has nothing left to do.
    reset();
    a = item('a', false), b = item('b', true), c = item('c', true);
    FinishTask finish = { { NULL, finishTask }, &a.work };
    documentWorkSubmit(&one, &a.work, DocumentWorkWaits);
    documentWorkSubmit(&one, &b.work, DocumentWorkFollows);
    pthread_create(&thread, NULL, finishOnMainThread, &finish);
    documentWorkSubmit(&one, &c.work, DocumentWorkWaits);
    CHECK(!strcmp(order, "ambc"));
    pthread_join(thread, NULL);
    runLoop();
    CHECK(!strcmp(order, "ambc") && disposed == 3 && one.active == 0);

    // Work that joins keeps the queue busy until it has ended too.
    reset();
    a = item('a', true), nested = item('n', false), b = item('b', true);
    a.inside = enterNested;
    documentWorkSubmit(&one, &a.work, DocumentWorkWaits);
    CHECK(!strcmp(order, "an") && one.active == 1);
    documentWorkSubmit(&one, &b.work, DocumentWorkFollows);
    runLoop();
    CHECK(!strcmp(order, "an"));
    documentWorkFinish(&nested.work, true);
    runLoop();
    CHECK(!strcmp(order, "anb") && one.active == 0);

    // Many threads, one at a time.
    reset();
    pthread_t threads[4];
    for (int i = 0; i < 4; i++)
        pthread_create(&threads[i], NULL, hammerCounter, NULL);
    for (int i = 0; i < 4; i++)
        pthread_join(threads[i], NULL);
    CHECK(counter == 8000 && two.active == 0 && two.first == NULL);

    if (failures == 0)
        printf("PASS appkit-document-work-queue\n");
    return failures != 0;
}
