import { abilityAccessCtrl, common } from '@kit.AbilityKit';
import { camera } from '@kit.CameraKit';
import { BusinessError } from '@kit.BasicServicesKit';
import { display } from '@kit.ArkUI';
import { image } from '@kit.ImageKit';

export async function cameraPermission(context: common.UIAbilityContext, prompt: boolean): Promise<boolean> {
  const manager = abilityAccessCtrl.createAtManager();
  const granted = await manager.checkAccessToken(context.applicationInfo.accessTokenId, 'ohos.permission.CAMERA');
  if (granted === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED) return true;
  if (!prompt) return false;
  const result = await manager.requestPermissionsFromUser(context, ['ohos.permission.CAMERA']);
  return result.authResults[0] === abilityAccessCtrl.GrantStatus.PERMISSION_GRANTED;
}

interface PendingCapture {
  reject: (error: Error) => void;
  resolve: (buffer: ArrayBuffer) => void;
  timer: number;
}

function displayDegrees(): number {
  try {
    return display.getDefaultDisplaySync().rotation * 90;
  } catch {
    return 0;
  }
}

function longAspect(profile: camera.Profile): number {
  return Math.max(profile.size.width, profile.size.height) / Math.min(profile.size.width, profile.size.height);
}

function selectProfile(profiles: camera.Profile[], aspect: number, pixels: number): camera.Profile | undefined {
  return profiles.slice().sort((left: camera.Profile, right: camera.Profile): number => {
    const leftSize = left.size.width * left.size.height;
    const rightSize = right.size.width * right.size.height;
    const leftScore = 4 * Math.abs(longAspect(left) - aspect) + Math.abs(Math.log(leftSize / pixels));
    const rightScore = 4 * Math.abs(longAspect(right) - aspect) + Math.abs(Math.log(rightSize / pixels));
    return leftScore - rightScore;
  })[0];
}

export class InlineCamera {
  private input: camera.CameraInput | undefined;
  private preview: camera.PreviewOutput | undefined;
  private photo: camera.PhotoOutput | undefined;
  private session: camera.PhotoSession | undefined;
  private pending: PendingCapture | undefined;
  private commands: Promise<void> = Promise.resolve();
  private sequence: number = 0;
  private aspect: number = 4 / 3;

  open(context: common.UIAbilityContext, surface: string): Promise<void> {
    const revision = ++this.sequence;
    const op = this.commands.then(async (): Promise<void> => {
      await this.release();
      if (revision !== this.sequence) return;
      try {
        const manager = camera.getCameraManager(context);
        const cameraDevice = manager.getSupportedCameras()
          .find((device: camera.CameraDevice): boolean =>
            device.cameraPosition === camera.CameraPosition.CAMERA_POSITION_BACK);
        if (!cameraDevice) throw new Error('camera_missing');
        const mode = camera.SceneMode.NORMAL_PHOTO;
        const profiles = manager.getSupportedOutputCapability(cameraDevice, mode);
        const preview = selectProfile(profiles.previewProfiles, 4 / 3, 900_000);
        if (!preview) throw new Error('preview_missing');
        const jpeg = profiles.photoProfiles.filter((profile: camera.Profile): boolean =>
          profile.format === camera.CameraFormat.CAMERA_FORMAT_JPEG);
        const photo = selectProfile(jpeg, longAspect(preview), 4_000_000);
        if (!photo) throw new Error('photo_missing');
        this.aspect = longAspect(preview);
        this.input = manager.createCameraInput(cameraDevice);
        await this.input.open();
        if (revision !== this.sequence) {
          await this.release();
          return;
        }
        this.preview = manager.createPreviewOutput(preview, surface);
        this.photo = manager.createPhotoOutput(photo);
        this.photo.on('photoAvailable', (error: BusinessError, shot: camera.Photo): void => {
          void this.acceptPhoto(error, shot, revision);
        });
        this.session = manager.createSession(mode) as camera.PhotoSession;
        this.session.beginConfig();
        this.session.addInput(this.input);
        this.session.addOutput(this.preview);
        this.session.addOutput(this.photo);
        await this.session.commitConfig();
        if (revision !== this.sequence) {
          await this.release();
          return;
        }
        this.updateRotation();
        await this.session.start();
      } catch (error) {
        await this.release();
        throw error as Error;
      }
    });
    this.commands = op.catch((): void => {});
    return op;
  }

  updateRotation(): number {
    const degrees = displayDegrees();
    const preview = this.preview;
    if (preview) {
      try {
        preview.setPreviewRotation(preview.getPreviewRotation(degrees), false);
      } catch {
        // The device can still provide its default preview rotation.
      }
    }
    return degrees % 180 === 0 ? 1 / this.aspect : this.aspect;
  }

  capture(): Promise<ArrayBuffer> {
    const output = this.photo;
    if (!output || this.pending) return Promise.reject(new Error('capture_unavailable'));
    return new Promise<ArrayBuffer>((resolve, reject) => {
      const request: PendingCapture = { resolve: resolve, reject: reject, timer: 0 };
      request.timer = setTimeout((): void => {
        if (this.pending === request) this.failCapture(new Error('photo_timeout'));
      }, 9000);
      this.pending = request;
      try {
        const settings: camera.PhotoCaptureSetting = {
          quality: camera.QualityLevel.QUALITY_LEVEL_MEDIUM,
          rotation: output.getPhotoRotation(displayDegrees()),
          mirror: false,
        };
        void output.capture(settings).catch((): void => {
          if (this.pending === request) this.failCapture(new Error('capture_failed'));
        });
      } catch {
        this.failCapture(new Error('capture_failed'));
      }
    });
  }

  close(): void {
    this.sequence += 1;
    this.failCapture(new Error('capture_closed'));
    const cleanup = this.commands.then((): Promise<void> => this.release());
    this.commands = cleanup.catch((): void => {});
  }

  private async acceptPhoto(error: BusinessError, shot: camera.Photo, revision: number): Promise<void> {
    let imageData: image.Image | undefined;
    const request = this.pending;
    try {
      imageData = shot?.main;
      if (!request || revision !== this.sequence) return;
      if ((error && error.code !== 0) || !imageData) throw new Error('capture_unavailable');
      const part = await imageData.getComponent(image.ComponentType.JPEG);
      if (this.pending !== request || revision !== this.sequence) return;
      if (!part.byteBuffer || part.byteBuffer.byteLength === 0) throw new Error('capture_empty');
      const buffer = part.byteBuffer.slice(0);
      this.pending = undefined;
      clearTimeout(request.timer);
      request.resolve(buffer);
    } catch {
      if (revision === this.sequence && this.pending === request) this.failCapture(new Error('capture_decode'));
    } finally {
      if (imageData) {
        try { await imageData.release(); } catch { /* The session may have already released the buffer. */ }
      }
    }
  }

  private failCapture(error: Error): void {
    const request = this.pending;
    if (!request) return;
    this.pending = undefined;
    clearTimeout(request.timer);
    request.reject(error);
  }

  private async release(): Promise<void> {
    const session = this.session;
    const input = this.input;
    const preview = this.preview;
    const photo = this.photo;
    this.session = undefined;
    this.input = undefined;
    this.preview = undefined;
    this.photo = undefined;
    if (session) {
      try { await session.stop(); } catch { /* The session may not have started. */ }
    }
    if (photo) {
      try { photo.off('photoAvailable'); } catch { /* Listener may already have been released. */ }
      try { await photo.release(); } catch { /* Continue releasing the other camera resources. */ }
    }
    if (preview) {
      try { await preview.release(); } catch { /* Continue releasing the other camera resources. */ }
    }
    if (input) {
      try { await input.close(); } catch { /* The input may not have opened. */ }
    }
    if (session) {
      try { await session.release(); } catch { /* The system may have already released the session. */ }
    }
  }
}
