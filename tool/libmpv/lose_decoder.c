// Wraps the system decoder so the test can take it away, like iOS does
// on lock or in background
#include <VideoToolbox/VideoToolbox.h>
#include <stdatomic.h>

static _Atomic(VTDecompressionSessionRef) session, lost;
static atomic_int none_left;

// With [for_good] no new decoder is given until the next call
void lose_decoder(int for_good) {
  none_left = for_good;
  lost = session;
}

static OSStatus create(CFAllocatorRef allocator, CMVideoFormatDescriptionRef format,
                       CFDictionaryRef wanted, CFDictionaryRef buffers,
                       const VTDecompressionOutputCallbackRecord *callback,
                       VTDecompressionSessionRef *res) {
  if (none_left) return kVTVideoDecoderNotAvailableNowErr;
  // [wanted] asks for hardware, which virtual machines lack
  OSStatus status = VTDecompressionSessionCreate(allocator, format, NULL, buffers, callback, res);
  if (!status) {
    session = *res;
    lost = NULL;
  }
  return status;
}

static OSStatus decode(VTDecompressionSessionRef with, CMSampleBufferRef sample,
                       VTDecodeFrameFlags flags, void *frame, VTDecodeInfoFlags *info) {
  if (with == lost) return kVTInvalidSessionErr;
  return VTDecompressionSessionDecodeFrame(with, sample, flags, frame, info);
}

__attribute__((used, section("__DATA,__interpose")))
static const struct { const void *with, *what; } interpose[] = {
  {create, VTDecompressionSessionCreate},
  {decode, VTDecompressionSessionDecodeFrame}};
