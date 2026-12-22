import { common, Want } from '@kit.AbilityKit';

@Entry
@Component
struct StatusBarPage {
  build() {
    Column({ space: 10 }) {
      Text('AxonHub')
        .fontSize(15)
        .fontWeight(FontWeight.Bold)
      Button('打开管理台')
        .fontSize(13)
        .height(32)
        .width('80%')
        .onClick(() => {
          const ctx = this.getUIContext().getHostContext() as common.UIExtensionContext;
          const want: Want = {
            bundleName: ctx.applicationInfo.name,
            abilityName: 'EntryAbility'
          };
          ctx.startAbility(want).catch((e: Error) => {
            console.error('open main window failed: ' + JSON.stringify(e));
          });
        })
    }
    .width('100%')
    .height('100%')
    .justifyContent(FlexAlign.Center)
  }
}
