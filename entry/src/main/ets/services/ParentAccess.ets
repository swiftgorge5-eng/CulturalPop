import { cryptoFramework } from '@kit.CryptoArchitectureKit';
import { userAuth } from '@kit.UserAuthenticationKit';

export function verifyParent(): Promise<boolean> {
  return new Promise<boolean>((resolve, reject) => {
    userAuth.getAvailableStatus(userAuth.UserAuthType.PIN, userAuth.AuthTrustLevel.ATL3);
    const random = cryptoFramework.createRandom().generateRandomSync(16);
    const params: userAuth.AuthParam = {
      challenge: random.data,
      authType: [userAuth.UserAuthType.PIN],
      authTrustLevel: userAuth.AuthTrustLevel.ATL3,
    };
    const widget: userAuth.WidgetParam = { title: '验证锁屏密码以打开家长页' };
    const request = userAuth.getUserAuthInstance(params, widget);
    request.on('result', {
      onResult(result: userAuth.UserAuthResult): void {
        try {
          request.off('result');
        } catch {
          // The widget may already have released its callback after the result.
        }
        resolve(result.result === userAuth.UserAuthResultCode.SUCCESS);
      },
    });
    try {
      request.start();
    } catch (error) {
      request.off('result');
      reject(error as Error);
    }
  });
}
