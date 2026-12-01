/* fixture sintético */
#include <errno.h>
#include <fcntl.h>
#include <stdlib.h>
#include <sys/ioctl.h>
#include "msm_kgsl.h"

struct tu_physical_device { int local_fd; };
struct tu_device { struct tu_physical_device *physical_device; };
struct tu_queue { struct tu_device *device; uint32_t msm_queue_id; };

static int
safe_ioctl(int fd, unsigned long request, void *arg)
{
   int ret;
   do {
      ret = ioctl(fd, request, arg);
   } while (ret == -1 && (errno == EINTR || errno == EAGAIN));
   return ret;
}

int
kgsl_submitqueue_new(struct tu_device *dev, int priority, uint32_t *queue_id)
{
   struct kgsl_drawctxt_create req = {
      .flags = 0,
   };

   int ret = safe_ioctl(dev->physical_device->local_fd, IOCTL_KGSL_DRAWCTXT_CREATE, &req);
   if (ret)
      return ret;

   *queue_id = req.drawctxt_id;

   return 0;
}

int
kgsl_queue_submit(struct tu_queue *queue)
{
   struct kgsl_gpu_command req = {};
   req.context_id = queue->msm_queue_id;

   int ret = safe_ioctl(queue->device->physical_device->local_fd,
                        IOCTL_KGSL_GPU_COMMAND, &req);
   if (ret)
      return -1;
   return 0;
}
