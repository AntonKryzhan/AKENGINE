"""Check the system Vulkan loader and enumerate adapters before headless CI."""
import argparse
import ctypes as c
import os


class InstanceInfo(c.Structure):
    _fields_ = [("sType", c.c_uint32), ("pNext", c.c_void_p), ("flags", c.c_uint32),
                ("application", c.c_void_p), ("layerCount", c.c_uint32), ("layers", c.c_void_p),
                ("extensionCount", c.c_uint32), ("extensions", c.c_void_p)]


def check(status, operation):
    if status != 0:
        raise RuntimeError(f"{operation} failed with VkResult {status}")


def devices():
    if os.name == "nt":
        # Match std.native_library, including its System32-only loader lookup.
        loader = c.WinDLL("vulkan-1.dll", winmode=0x800)
    else:
        loader = c.CDLL("libvulkan.so.1")
    handle, count = c.c_void_p, c.c_uint32
    loader.vkCreateInstance.argtypes = [c.POINTER(InstanceInfo), c.c_void_p, c.POINTER(handle)]
    loader.vkEnumeratePhysicalDevices.argtypes = [handle, c.POINTER(count), c.POINTER(handle)]
    loader.vkGetPhysicalDeviceProperties.argtypes = [handle, c.c_void_p]
    loader.vkGetPhysicalDeviceProperties.restype = None
    loader.vkDestroyInstance.argtypes = [handle, c.c_void_p]
    loader.vkDestroyInstance.restype = None
    instance = handle()
    check(loader.vkCreateInstance(c.byref(InstanceInfo(sType=1)), None, c.byref(instance)), "vkCreateInstance")
    try:
        n = count()
        enumerate_devices = loader.vkEnumeratePhysicalDevices
        check(enumerate_devices(instance, c.byref(n), None), "vkEnumeratePhysicalDevices(count)")
        if not n.value:
            raise RuntimeError("The Vulkan loader found no adapters")
        handles = (handle * n.value)()
        check(enumerate_devices(instance, c.byref(n), handles), "vkEnumeratePhysicalDevices(list)")
        result = []
        for device in handles[:n.value]:
            # VkPhysicalDeviceProperties starts with five uint32 fields and a 256 byte name.
            raw = (c.c_uint64 * 512)()
            loader.vkGetPhysicalDeviceProperties(device, raw)
            fields = (c.c_uint32 * 5).from_buffer(raw)
            name = bytes(raw)[20:276].split(b"\0", 1)[0].decode("utf-8", "replace")
            print(f"Vulkan adapter {name} type={fields[4]} vendor={fields[2]:04x} driver={fields[1]}")
            result.append((fields[4], name))
        return result
    finally:
        loader.vkDestroyInstance(instance, None)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--require-software", action="store_true")
    args = parser.parse_args()
    adapters = devices()
    if args.require_software and not any(kind == 4 for kind, _ in adapters):
        raise SystemExit("Required CPU Vulkan adapter is unavailable")
