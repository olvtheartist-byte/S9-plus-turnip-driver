#pragma once
#include <stddef.h>
#include <stdint.h>
#include <linux/ioctl.h>
#define KGSL_IOC_TYPE 0x09
struct kgsl_device_getproperty { unsigned int type; void *value; size_t sizebytes; };
struct kgsl_drawctxt_create { unsigned int flags; unsigned int drawctxt_id; };
struct kgsl_gpu_command { uint64_t flags; uint64_t cmdlist; unsigned int cmdsize; unsigned int numcmds;
  uint64_t objlist; unsigned int objsize; unsigned int numobjs; uint64_t synclist; unsigned int syncsize;
  unsigned int numsyncs; unsigned int context_id; unsigned int timestamp; };
#define IOCTL_KGSL_DEVICE_GETPROPERTY _IOWR(KGSL_IOC_TYPE, 0x2, struct kgsl_device_getproperty)
#define IOCTL_KGSL_DRAWCTXT_CREATE _IOWR(KGSL_IOC_TYPE, 0x13, struct kgsl_drawctxt_create)
#define IOCTL_KGSL_GPU_COMMAND _IOWR(KGSL_IOC_TYPE, 0x4A, struct kgsl_gpu_command)
