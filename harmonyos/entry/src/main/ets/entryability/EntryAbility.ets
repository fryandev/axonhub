import { AbilityConstant, ConfigurationConstant, UIAbility, Want, wantAgent, WantAgent } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { window } from '@kit.ArkUI';
import { backgroundTaskManager } from '@kit.BackgroundTasksKit';
import { statusBarManager } from '@kit.DeskTopExtensionKit';
import { image } from '@kit.ImageKit';
import { BusinessError, emitter } from '@kit.BasicServicesKit';

const DOMAIN = 0x1234;
const TAG = 'AxonHub';

export default class EntryAbility extends UIAbility {
  private windowStageRef?: window.WindowStage;
  private mainWindowRef?: window.Window;
  private allowTerminate: boolean = false;
  private statusBarAdded: boolean = false;

  onPrepareToTerminate(): boolean {
    if (this.allowTerminate) {
      return false;
    }
    hilog.info(DOMAIN, TAG, 'onPrepareToTerminate: hideAbility to status bar, keep gateway running');
    this.context.hideAbility().then(() => {
      hilog.info(DOMAIN, TAG, 'hideAbility ok');
    }).catch((e: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'hideAbility error: %{public}s', JSON.stringify(e));
      try {
        const mw = this.mainWindowRef || (this.windowStageRef ? this.windowStageRef.getMainWindowSync() : undefined);
        mw?.minimize().catch(() => {});
      } catch (_) {
      }
    });
    return true;
  }

  private rightMenuHandler = (data: emitter.EventData): void => {
    try {
      const raw = data.data as Record<string, Object> | undefined;
      const code = raw ? String(raw['menuCode'] || '') : '';
      hilog.info(DOMAIN, TAG, 'rightMenuClick menuCode=%{public}s', code);
      if (code === 'exit_service') {
        this.exitService();
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'rightMenuHandler error: %{public}s', JSON.stringify(e));
    }
  };

  private iconClickHandler = (_data: emitter.EventData): void => {
    hilog.info(DOMAIN, TAG, 'statusBarIconClick: show main window directly');
    this.context.showAbility().then(() => {
      hilog.info(DOMAIN, TAG, 'icon click showAbility ok');
    }).catch((e: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'icon click showAbility error: %{public}s', JSON.stringify(e));
      this.context.startAbility({
        bundleName: this.context.applicationInfo.name,
        abilityName: 'EntryAbility'
      }).catch((e2: BusinessError) => {
        hilog.error(DOMAIN, TAG, 'icon click startAbility fallback error: %{public}s', JSON.stringify(e2));
      });
    });
  };

  exitService(): void {
    this.allowTerminate = true;
    backgroundTaskManager.stopBackgroundRunning(this.context).catch(() => {});
    this.context.terminateSelf().then(() => {
      hilog.info(DOMAIN, TAG, 'terminateSelf ok');
    }).catch((e: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'terminateSelf error: %{public}s', JSON.stringify(e));
    });
  }

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onCreate');
    this.saveImportUrl(want);
    try {
      statusBarManager.on('rightMenuClick', this.rightMenuHandler);
      statusBarManager.on('statusBarIconClick', this.iconClickHandler);
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'rightMenuClick on failed: %{public}s', JSON.stringify(e));
    }
    void this.setupStatusBar();
    this.startKeepAlive();
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    this.saveImportUrl(want);
    void this.setupStatusBar();
    this.context.showAbility().then(() => {
      hilog.info(DOMAIN, TAG, 'showAbility ok');
    }).catch((e: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'showAbility error: %{public}s', JSON.stringify(e));
    });
    try {
      if (this.windowStageRef) {
        this.windowStageRef.getMainWindowSync().show().catch((e: BusinessError) => {
          hilog.error(DOMAIN, TAG, 'show mainWindow error: %{public}s', JSON.stringify(e));
        });
      }
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'show exception: %{public}s', JSON.stringify(e));
    }
  }

  saveImportUrl(want: Want): void {
    try {
      const params = want.parameters as Record<string, Object> | undefined;
      const url = params ? (params['importUrl'] as string || '') : '';
      AppStorage.setOrCreate('importUrl', url);
      hilog.info(DOMAIN, TAG, 'importUrl=%{public}s', url);
    } catch (e) {
      AppStorage.setOrCreate('importUrl', '');
    }
  }

  onDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onDestroy');
    try {
      statusBarManager.off('rightMenuClick', this.rightMenuHandler);
      statusBarManager.off('statusBarIconClick', this.iconClickHandler);
    } catch (_) {
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageCreate');
    this.windowStageRef = windowStage;
    try {
      this.mainWindowRef = windowStage.getMainWindowSync();
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'getMainWindowSync error: %{public}s', JSON.stringify(e));
    }

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      hilog.info(DOMAIN, TAG, 'Succeeded in loading the content.');
    });

    try {
      this.context.getApplicationContext().setColorMode(ConfigurationConstant.ColorMode.COLOR_MODE_NOT_SET);
    } catch (err) {
      hilog.error(DOMAIN, TAG, 'Failed to set colorMode. Cause: %{public}s', JSON.stringify(err));
    }

  }

  async setupStatusBar(): Promise<void> {
    if (this.statusBarAdded) {
      return;
    }
    try {
      const resourceMgr = this.context.resourceManager;
      const whiteData = resourceMgr.getRawFileContentSync('statusbar_white.svg');
      const blackData = resourceMgr.getRawFileContentSync('statusbar_black.svg');
      const whiteSource = image.createImageSource(whiteData.buffer as ArrayBuffer);
      const blackSource = image.createImageSource(blackData.buffer as ArrayBuffer);
      const whitePix = await whiteSource.createPixelMap({ desiredSize: { width: 48, height: 48 } });
      const blackPix = await blackSource.createPixelMap({ desiredSize: { width: 48, height: 48 } });
      const wInfo = whitePix.getImageInfoSync();
      hilog.info(DOMAIN, TAG, 'statusbar pixelmap size: %{public}d x %{public}d', wInfo.size.width, wInfo.size.height);

      const icon: statusBarManager.StatusBarIcon = {
        white: whitePix,
        black: blackPix
      };
      const operation: statusBarManager.QuickOperation = {
        abilityName: '',
        title: 'AxonHub',
        height: 1,
        moduleName: 'entry'
      };
      const menuAction: statusBarManager.StatusBarMenuAction = {
        abilityName: 'EntryAbility'
      };
      const menuItem: statusBarManager.StatusBarMenuItem = {
        title: '显示主窗口',
        menuAction: menuAction
      };
      const exitMenuAction: statusBarManager.StatusBarMenuAction = {
        abilityName: 'EntryAbility',
        notifyOnly: true
      };
      const exitMenuItem: statusBarManager.StatusBarMenuItem = {
        title: '退出服务并停止网关',
        menuAction: exitMenuAction,
        menuCode: 'exit_service'
      };
      const item: statusBarManager.StatusBarItem = {
        icons: icon,
        quickOperation: operation,
        statusBarGroupMenu: [[menuItem, exitMenuItem]],
        hoverTips: 'AxonHub 本地网关'
      };
      statusBarManager.addToStatusBar(this.context, item);
      this.statusBarAdded = true;
      hilog.info(DOMAIN, TAG, 'status bar icon added');
    } catch (e) {
      hilog.error(DOMAIN, TAG, 'status bar setup failed: %{public}s', JSON.stringify(e));
    }
  }

  startKeepAlive(): void {
    const wantAgentInfo: wantAgent.WantAgentInfo = {
      wants: [
        {
          bundleName: this.context.applicationInfo.name,
          abilityName: 'EntryAbility'
        }
      ],
      actionType: wantAgent.OperationType.START_ABILITY,
      requestCode: 0,
      actionFlags: [wantAgent.WantAgentFlags.UPDATE_PRESENT_FLAG]
    };
    wantAgent.getWantAgent(wantAgentInfo).then((wantAgentObj: WantAgent) => {
      backgroundTaskManager.startBackgroundRunning(this.context, ['taskKeeping'], wantAgentObj)
        .then(() => {
          hilog.info(DOMAIN, TAG, 'startBackgroundRunning taskKeeping ok');
        })
        .catch((e: BusinessError) => {
          hilog.error(DOMAIN, TAG, 'startBackgroundRunning failed: %{public}s', JSON.stringify(e));
        });
    }).catch((e: BusinessError) => {
      hilog.error(DOMAIN, TAG, 'getWantAgent failed: %{public}s', JSON.stringify(e));
    });
  }

  onWindowStageDestroy(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onWindowStageDestroy');
    this.windowStageRef = undefined;
    this.mainWindowRef = undefined;
  }

  onForeground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, TAG, '%{public}s', 'Ability onBackground');
  }
}
