import { UIAbility } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { NAVY, WHITE } from '../config/Palette';
import { clearCaptureCache } from '../services/Photos';

export default class EntryAbility extends UIAbility {
  onWindowStageCreate(stage: window.WindowStage): void {
    clearCaptureCache(this.context);
    stage.loadContent('pages/Index');
    void stage.getMainWindow().then((mainWindow: window.Window): Promise<void> => {
      return mainWindow.setWindowSystemBarProperties({
        statusBarColor: NAVY,
        statusBarContentColor: WHITE,
        navigationBarColor: NAVY,
        navigationBarContentColor: WHITE,
      });
    }).catch((): void => {});
  }
}
