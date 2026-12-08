// Host regression test for CAMetalLayer / CAMetalLayerSurfaceProvider lifetime ordering.
// Exercises deferred native-surface destruction across main and background threads,
// synchronous clearMetalSurfaceLayer: before async detachMetalSurface:/destroyMetalSurface:,
// rapid teardown + recreate, error-path cleanup, and X11 invalidated-parent guards.
//
//   c++ -std=c++17 tests/quartzcore-metal-surface-lifetime-host.cpp -lpthread -o /tmp/metal-surface-lifetime-host
//   /tmp/metal-surface-lifetime-host
//
// Exit status 0 when every check passes, 1 when one fails.

#include <atomic>
#include <cstdint>
#include <cstdio>
#include <deque>
#include <functional>
#include <map>
#include <memory>
#include <mutex>
#include <set>
#include <string>
#include <thread>
#include <vector>

namespace {

struct FakeNativeSurface {
	enum Kind { None = 0, Xlib = 1, Wayland = 2 } kind = None;
	uint64_t handle = 0;
};

struct FakeProvider {
	std::mutex stateMutex;
	uint64_t nextHandle = 100;
	uintptr_t parentWindowHandle = 0x1234;
	std::map<uintptr_t, uint64_t> activeByLayer;
	std::set<uint64_t> liveNativeHandles;
	std::set<uint64_t> detachedHandles;
	std::set<uint64_t> liveVkSurfaces;
	std::set<uint64_t> liveVkSwapchains;
	std::map<uint64_t, uint64_t> vkSurfaceToNative;
	std::vector<std::string> log;
	bool violation = false;
	std::thread::id mainThread = std::this_thread::get_id();
	std::deque<std::function<void()>> mainQueue;
	std::mutex queueMutex;

	void enqueueMain(std::function<void()> fn) {
		std::scoped_lock lock(queueMutex);
		mainQueue.push_back(std::move(fn));
	}

	void drainMainQueue() {
		for (;;) {
			std::function<void()> fn;
			{
				std::scoped_lock lock(queueMutex);
				if (mainQueue.empty()) {
					return;
				}
				fn = std::move(mainQueue.front());
				mainQueue.pop_front();
			}
			fn();
		}
	}

	FakeNativeSurface createMetalSurface(uintptr_t layer, FakeNativeSurface::Kind kind) {
		if (std::this_thread::get_id() != mainThread) {
			violation = true;
			log.push_back("VIOLATION_off_main_create");
			return {};
		}
		std::scoped_lock lock(stateMutex);
		if (kind == FakeNativeSurface::Xlib && parentWindowHandle == 0) {
			return {};
		}
		if (activeByLayer.count(layer)) {
			return { kind, activeByLayer[layer] };
		}
		uint64_t h = ++nextHandle;
		activeByLayer[layer] = h;
		liveNativeHandles.insert(h);
		log.push_back("create_native_" + std::to_string(h));
		return { kind, h };
	}

	void clearMetalSurfaceLayer(uintptr_t layer) {
		std::scoped_lock lock(stateMutex);
		activeByLayer.erase(layer);
	}

	void detachMetalSurface(FakeNativeSurface s) {
		if (std::this_thread::get_id() != mainThread) {
			violation = true;
			log.push_back("VIOLATION_off_main_detach");
			return;
		}
		std::scoped_lock lock(stateMutex);
		if (s.handle == 0 || !liveNativeHandles.count(s.handle)) {
			return;
		}
		for (auto it = activeByLayer.begin(); it != activeByLayer.end();) {
			if (it->second == s.handle) {
				it = activeByLayer.erase(it);
			} else {
				++it;
			}
		}
		detachedHandles.insert(s.handle);
		log.push_back("detach_native_" + std::to_string(s.handle));
	}

	void destroyMetalSurface(FakeNativeSurface s) {
		if (std::this_thread::get_id() != mainThread) {
			violation = true;
			log.push_back("VIOLATION_off_main_destroy");
			return;
		}
		std::scoped_lock lock(stateMutex);
		if (s.handle == 0 || !liveNativeHandles.count(s.handle)) {
			return;
		}
		for (auto& [vkSurf, nat] : vkSurfaceToNative) {
			if (nat == s.handle && liveVkSurfaces.count(vkSurf)) {
				violation = true;
				log.push_back("VIOLATION_native_destroyed_before_vksurface");
			}
		}
		for (auto it = activeByLayer.begin(); it != activeByLayer.end();) {
			if (it->second == s.handle) {
				it = activeByLayer.erase(it);
			} else {
				++it;
			}
		}
		detachedHandles.erase(s.handle);
		liveNativeHandles.erase(s.handle);
		if (s.kind == FakeNativeSurface::Xlib && parentWindowHandle == 0) {
			log.push_back("skip_x11_destroy_invalidated_parent_" + std::to_string(s.handle));
			return;
		}
		log.push_back("destroy_native_" + std::to_string(s.handle));
	}
};

struct SurfaceOwner {
	FakeProvider* provider;
	FakeNativeSurface surface;
	std::atomic<bool> armed { true };

	SurfaceOwner(FakeProvider* p, FakeNativeSurface s) : provider(p), surface(s) {}

	void releaseSurface() {
		if (!armed.exchange(false, std::memory_order_acq_rel)) {
			return;
		}
		if (std::this_thread::get_id() == provider->mainThread) {
			provider->destroyMetalSurface(surface);
		} else {
			FakeProvider* p = provider;
			FakeNativeSurface s = surface;
			p->enqueueMain([p, s]() { p->destroyMetalSurface(s); });
		}
	}

	~SurfaceOwner() {
		releaseSurface();
	}
};

int failures = 0;

void expect(bool cond, const char* msg) {
	std::printf("  %-4s %s\n", cond ? "ok" : "FAIL", msg);
	if (!cond) {
		++failures;
	}
}

void testWaiterHoldsSwapchainAcrossTearDownAndRecreate() {
	FakeProvider p;
	uintptr_t layer = 0xCAFE;

	auto s1 = p.createMetalSurface(layer, FakeNativeSurface::Wayland);
	uint64_t vkSurf1 = 1001;
	uint64_t vkSwap1 = 2001;
	p.liveVkSurfaces.insert(vkSurf1);
	p.liveVkSwapchains.insert(vkSwap1);
	p.vkSurfaceToNative[vkSurf1] = s1.handle;

	std::function<void()> onVkSurfaceDestroyed;
	{
		auto owner = std::make_shared<SurfaceOwner>(&p, s1);
		onVkSurfaceDestroyed = [owner]() { owner->releaseSurface(); };
	}

	// Simulate main-thread teardown + immediate recreate while waiter holds vkSwap1.
	p.detachMetalSurface(s1);
	expect(p.liveNativeHandles.count(s1.handle) == 1, "native surface #1 stays alive after detach while waiter holds swapchain");

	auto s2 = p.createMetalSurface(layer, FakeNativeSurface::Wayland);
	expect(s2.handle != s1.handle, "detached layer gets a fresh native surface #2 without colliding");
	expect(p.activeByLayer[layer] == s2.handle, "active layer mapping points to surface #2");

	std::thread waiter([&]() {
		p.liveVkSwapchains.erase(vkSwap1);
		p.liveVkSurfaces.erase(vkSurf1);
		onVkSurfaceDestroyed();
	});
	waiter.join();

	expect(!p.violation, "no off-main-thread or premature native destroy occurred");
	expect(p.liveNativeHandles.count(s1.handle) == 1, "surface #1 waits for main queue drain when callback ran on waiter thread");
	p.drainMainQueue();
	expect(p.liveNativeHandles.count(s1.handle) == 0, "main queue drain destroys detached native surface #1");
	expect(p.activeByLayer[layer] == s2.handle && p.liveNativeHandles.count(s2.handle) == 1,
	       "destroying surface #1 leaves replacement surface #2 untouched");

	p.destroyMetalSurface(s1);
	expect(!p.violation, "second destroyMetalSurface on already destroyed handle is a no-op");
}

void testOffMainThreadDeallocClearsLayerBeforeAsyncDetach() {
	FakeProvider p;
	uintptr_t layer = 0xDEAD;
	auto s1 = p.createMetalSurface(layer, FakeNativeSurface::Wayland);
	uint64_t vkSurf = 1003;
	p.liveVkSurfaces.insert(vkSurf);
	p.vkSurfaceToNative[vkSurf] = s1.handle;

	std::function<void()> onVkSurfaceDestroyed;
	{
		auto owner = std::make_shared<SurfaceOwner>(&p, s1);
		onVkSurfaceDestroyed = [owner]() { owner->releaseSurface(); };
	}

	std::thread deallocThread([&]() {
		p.clearMetalSurfaceLayer(layer);
		p.enqueueMain([&p, s1]() { p.detachMetalSurface(s1); });
		p.liveVkSurfaces.erase(vkSurf);
		onVkSurfaceDestroyed();
	});
	deallocThread.join();

	// Before main queue runs, layer pointer is already gone from activeByLayer (no UAF in stackMetalSurfacesAbove:).
	expect(p.activeByLayer.count(layer) == 0, "off-main-thread dealloc clears layer key synchronously before async detach");
	expect(p.liveNativeHandles.count(s1.handle) == 1, "native surface awaits main-thread detach/destroy");
	p.drainMainQueue();
	expect(!p.violation && p.liveNativeHandles.count(s1.handle) == 0, "main-thread drain detaches and destroys cleanly");
}

void testFailurePathsAndInvalidatedX11Parent() {
	FakeProvider p;
	uintptr_t layer = 0xBEEF;
	auto s = p.createMetalSurface(layer, FakeNativeSurface::Wayland);
	uint64_t vkSurf = 1002;
	p.liveVkSurfaces.insert(vkSurf);
	p.vkSurfaceToNative[vkSurf] = s.handle;

	{
		auto owner = std::make_shared<SurfaceOwner>(&p, s);
		p.liveVkSurfaces.erase(vkSurf);
		(void)owner;
	}
	expect(!p.violation && p.liveNativeHandles.count(s.handle) == 0 && p.activeByLayer.count(layer) == 0,
	       "Layer::make failure destroys native surface strictly after VkSurfaceKHR");

	uintptr_t xLayer = 0xFACE;
	auto xs = p.createMetalSurface(xLayer, FakeNativeSurface::Xlib);
	p.parentWindowHandle = 0;
	auto failedCreate = p.createMetalSurface(0xF00D, FakeNativeSurface::Xlib);
	expect(failedCreate.handle == 0, "X11 createMetalSurface rejects invalidated parent");
	p.destroyMetalSurface(xs);
	expect(p.liveNativeHandles.count(xs.handle) == 0 && p.activeByLayer.count(xLayer) == 0,
	       "X11 cleanup removes tracking safely when parent X11 window is None");
}

} // namespace

int main() {
	testWaiterHoldsSwapchainAcrossTearDownAndRecreate();
	testOffMainThreadDeallocClearsLayerBeforeAsyncDetach();
	testFailurePathsAndInvalidatedX11Parent();
	std::printf("RESULT: %s\n", failures ? "FAIL" : "PASS");
	return failures ? 1 : 0;
}
