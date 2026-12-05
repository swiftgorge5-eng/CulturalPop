import assert from 'node:assert/strict';
import { readFile } from 'node:fs/promises';
import { stripTypeScriptTypes } from 'node:module';
import { test } from 'node:test';

const url = (value) => `data:text/javascript;base64,${Buffer.from(value).toString('base64')}`;
const native = url(`
  const jpeg = { format: 1, size: { width: 2400, height: 1800 } };
  const preview = { format: 0, size: { width: 960, height: 720 } };
  export const listeners = [];
  export const lifecycle = [];
  const manager = {
    getSupportedCameras: () => [{ cameraPosition: 1 }],
    getSupportedOutputCapability: () => ({ previewProfiles: [preview], photoProfiles: [jpeg] }),
    createCameraInput: () => ({ open: async () => {}, close: async () => { lifecycle.push('input'); } }),
    createPreviewOutput: () => ({ setPreviewRotation() {}, getPreviewRotation: () => 90,
      release: async () => { lifecycle.push('preview'); } }),
    createPhotoOutput: () => ({ on: (_event, cb) => listeners.push(cb), off() {},
      getPhotoRotation: () => 90, capture: async () => {},
      release: async () => { lifecycle.push('photo'); } }),
    createSession: () => ({
      beginConfig() {}, addInput() {}, addOutput() {}, commitConfig: async () => {}, start: async () => {},
      stop: async () => { lifecycle.push('stop'); }, release: async () => { lifecycle.push('session'); },
    }),
  };
  export const camera = {
    getCameraManager: () => manager, CameraPosition: { CAMERA_POSITION_BACK: 1 },
    SceneMode: { NORMAL_PHOTO: 1 }, CameraFormat: { CAMERA_FORMAT_JPEG: 1 },
    QualityLevel: { QUALITY_LEVEL_MEDIUM: 1 },
  };
  export const display = { getDefaultDisplaySync: () => ({ rotation: 0 }) };
  export const image = { ComponentType: { JPEG: 1 } };
`);
const file = new URL('../entry/src/main/ets/services/InlineCamera.ets', import.meta.url);
const code = stripTypeScriptTypes(await readFile(file, 'utf8'))
  .replace(/^import \{ (?:abilityAccessCtrl, common|BusinessError) \}.*\n/gm, '')
  .replace(/@kit\.(?:CameraKit|ArkUI|ImageKit)/g, native);
const { InlineCamera } = await import(url(code));
const { listeners, lifecycle } = await import(native);

test('关闭预览取消正在拍摄的请求，上一会话的迟到图片不被下一次拍摄接收', async () => {
  const camera = new InlineCamera();
  await camera.open({}, 'surface-1');
  assert.equal(camera.updateRotation(), .75);
  const old = camera.capture();
  const canceled = assert.rejects(old, /capture_closed/);
  camera.close();
  await canceled;
  await camera.open({}, 'surface-2');
  assert.deepEqual(lifecycle, ['stop', 'photo', 'preview', 'input', 'session']);

  const pending = camera.capture();
  let released = 0;
  function frame(value) {
    return { main: {
      getComponent: async () => ({ byteBuffer: new Uint8Array([value]).buffer }),
      release: async () => { released += 1; },
    } };
  }

  listeners[0](undefined, frame(1));
  listeners[1](undefined, frame(2));
  assert.deepEqual([...new Uint8Array(await pending)], [2]);
  assert.equal(released, 2);
  camera.close();
});
