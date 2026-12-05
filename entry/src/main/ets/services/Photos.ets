import { common } from '@kit.AbilityKit';
import { fileIo } from '@kit.CoreFileKit';
import { image } from '@kit.ImageKit';
import { photoAccessHelper } from '@kit.MediaLibraryKit';

const MAX_EDGE: number = 1440;
const MAX_SOURCE_PIXELS: number = 90_000_000;

export class PhotoFrame {
  readonly pixelMap: image.PixelMap;
  readonly width: number;
  readonly height: number;
  private readers: number = 0;
  private retired: boolean = false;

  constructor(pixelMap: image.PixelMap, width: number, height: number) {
    this.pixelMap = pixelMap;
    this.width = width;
    this.height = height;
  }

  retain(): void { this.readers += 1; }

  drop(): void {
    this.readers -= 1;
    this.releaseIfDone();
  }

  retire(): void {
    this.retired = true;
    this.releaseIfDone();
  }

  private releaseIfDone(): void {
    if (this.retired && this.readers === 0) {
      void this.pixelMap.release().catch((): void => {});
    }
  }
}

function removeCapture(path: string): void {
  try { fileIo.unlinkSync(path); } catch { /* The OS may have already cleared the cache. */ }
}

export function clearCaptureCache(context: common.Context): void {
  try {
    const names: string[] = fileIo.listFileSync(context.cacheDir);
    for (const name of names) {
      if (/^culturalpop-capture-[0-9]+\.jpg$/.test(name)) removeCapture(context.cacheDir + '/' + name);
    }
  } catch { /* A newly created cache may have no entries. */ }
}

async function orientPixel(pixel: image.PixelMap, orientation: string): Promise<void> {
  switch (orientation.toLowerCase()) {
    case '2': case 'top-right': await pixel.flip(true, false); break;
    case '3': case 'bottom-right': await pixel.rotate(180); break;
    case '4': case 'bottom-left': await pixel.flip(false, true); break;
    case '5': case 'left-top':
      await pixel.flip(true, false);
      await pixel.rotate(270);
      break;
    case '6': case 'right-top': await pixel.rotate(90); break;
    case '7': case 'right-bottom':
      await pixel.flip(true, false);
      await pixel.rotate(90);
      break;
    case '8': case 'left-bottom': await pixel.rotate(270); break;
  }
}

async function decodeSource(source: image.ImageSource): Promise<PhotoFrame> {
  let pixel: image.PixelMap | undefined;
  try {
    const info = await source.getImageInfo();
    const orientation = await source.getImageProperty(image.PropertyKey.ORIENTATION)
      .catch((): string => '1');
    const width = info.size.width;
    const height = info.size.height;
    if (width < 32 || height < 32 || width * height > MAX_SOURCE_PIXELS) throw new Error('image_size');
    const scale = Math.min(1, MAX_EDGE / Math.max(width, height));
    const options: image.DecodingOptions = {
      desiredSize: { width: Math.round(width * scale), height: Math.round(height * scale) },
      desiredPixelFormat: image.PixelMapFormat.RGBA_8888,
      editable: true,
    };
    pixel = await source.createPixelMap(options);
    await orientPixel(pixel, orientation);
    const decoded = await pixel.getImageInfo();
    return new PhotoFrame(pixel, decoded.size.width, decoded.size.height);
  } catch (error) {
    if (pixel) await pixel.release().catch((): void => {});
    throw new Error('photo_decode');
  } finally {
    await source.release().catch((): void => {});
  }
}

export function decodeCapturedPhoto(bytes: ArrayBuffer): Promise<PhotoFrame> {
  return decodeSource(image.createImageSource(bytes));
}

async function decodePhoto(uri: string): Promise<PhotoFrame> {
  const descriptor = fileIo.openSync(uri, fileIo.OpenMode.READ_ONLY);
  try {
    return await decodeSource(image.createImageSource(descriptor.fd));
  } finally {
    fileIo.closeSync(descriptor);
  }
}

export async function selectPhoto(): Promise<PhotoFrame | undefined> {
  const picker = new photoAccessHelper.PhotoViewPicker();
  const options = new photoAccessHelper.PhotoSelectOptions();
  options.MIMEType = photoAccessHelper.PhotoViewMIMETypes.IMAGE_TYPE;
  options.maxSelectNumber = 1;
  const result = await picker.select(options);
  if (!result.photoUris.length) return undefined;
  return await decodePhoto(result.photoUris[0]);
}
