import { textRecognition, faceDetector } from '@kit.CoreVisionKit';
import { image } from '@kit.ImageKit';
import { util } from '@kit.ArkTS';
import { http } from '@kit.NetworkKit';
import { CLOUD_ANALYZE_URL, CLOUD_ACCESS_TOKEN, CONSENT_VERSION, PRIVACY_POLICY_URL } from '../config/Release';
import { Bubble, LiveResult, Point, VisibleLine, liveDiscoveries, localDiscoveries } from '../domain/Discovery';
import { PhotoFrame } from './Photos';

export const CLOUD_AVAILABLE: boolean = /^https:\/\/[^\s/?#]+\/v1\/analyze$/.test(CLOUD_ANALYZE_URL) &&
  /^https:\/\/[^\s]+$/.test(PRIVACY_POLICY_URL);

export async function analyzeLocally(frame: PhotoFrame, context: string): Promise<Bubble[]> {
  if (!await textRecognition.init()) throw new Error('ocr_unavailable');
  try {
    const info: textRecognition.VisionInfo = { pixelMap: frame.pixelMap };
    const options: textRecognition.TextRecognitionConfiguration = { isDirectionDetectionSupported: true };
    const result = await textRecognition.recognizeText(info, options);
    const lines: VisibleLine[] = [];
    for (const block of result.blocks) {
      for (const line of block.lines) {
        const points: Point[] = line.cornerPoints.map((point: textRecognition.PixelPoint): Point => {
          return { x: point.x, y: point.y };
        });
        lines.push({ text: line.value, points: points });
      }
    }
    return localDiscoveries(lines, frame.width, frame.height, context);
  } finally {
    await textRecognition.release().catch((): void => {});
  }
}

async function verifyNoFace(frame: PhotoFrame): Promise<void> {
  try {
    if (!await faceDetector.init()) throw new Error('face_check_unavailable');
    try {
      const input: faceDetector.VisionInfo = { pixelMap: frame.pixelMap };
      if ((await faceDetector.detect(input)).length > 0) throw new Error('face_found');
    } finally {
      await faceDetector.release().catch((): void => {});
    }
  } catch {
    throw new Error('privacy_check_blocked');
  }
}

interface CloudInput { jpeg: string; context: string; consentVersion: string; }

async function prepareImage(pixelMap: image.PixelMap): Promise<string> {
  const packer = image.createImagePacker();
  try {
    const options: image.PackingOption = { format: 'image/jpeg', quality: 84 };
    let bytes = await packer.packing(pixelMap, options);
    if (bytes.byteLength > 1_200_000) {
      options.quality = 67;
      bytes = await packer.packing(pixelMap, options);
    }
    if (bytes.byteLength > 1_200_000) throw new Error('photo_too_large');
    return new util.Base64Helper().encodeToStringSync(new Uint8Array(bytes));
  } finally {
    await packer.release().catch((): void => {});
  }
}

export class CloudAnalysis {
  private request: http.HttpRequest | undefined;
  private cancelled: boolean = false;

  cancel(): void {
    this.cancelled = true;
    this.request?.destroy();
    this.request = undefined;
  }

  async run(frame: PhotoFrame, context: string): Promise<LiveResult> {
    if (!CLOUD_AVAILABLE || this.cancelled) throw new Error('cloud_unavailable');
    await verifyNoFace(frame);
    if (this.cancelled) throw new Error('cancelled');
    const jpeg = await prepareImage(frame.pixelMap);
    if (this.cancelled) throw new Error('cancelled');
    const request = http.createHttp();
    this.request = request;
    const body: CloudInput = { jpeg: jpeg, context: context, consentVersion: CONSENT_VERSION };
    const options: http.HttpRequestOptions = {
      method: http.RequestMethod.POST,
      header: { 'Content-Type': 'application/json', 'Accept': 'application/json',
        'Authorization': CLOUD_ACCESS_TOKEN ? 'Bearer ' + CLOUD_ACCESS_TOKEN : '' },
      extraData: JSON.stringify(body),
      expectDataType: http.HttpDataType.STRING,
      connectTimeout: 7000,
      readTimeout: 25000,
      usingCache: false,
    };
    try {
      const response = await request.request(CLOUD_ANALYZE_URL, options);
      if (response.responseCode !== 200 || typeof response.result !== 'string' || response.result.length > 16_384) {
        throw new Error('cloud_response');
      }
      return liveDiscoveries(response.result, context);
    } finally {
      if (this.request === request) {
        this.request = undefined;
        request.destroy();
      }
    }
  }
}
