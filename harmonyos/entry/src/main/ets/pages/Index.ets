import { common } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { http } from '@kit.NetworkKit';
import { webview } from '@kit.ArkWeb';
import * as native from 'libaxonhub_native.so';

const PORT = 8090;

@Entry
@Component
struct Index {
  @State status: string = 'AxonHub 启动中...';
  @State ready: boolean = false;
  private controller: webview.WebviewController = new webview.WebviewController();
  private attempts: number = 0;

  aboutToAppear(): void {
    const ctx = this.getUIContext().getHostContext() as common.UIAbilityContext;
    const lib = `${ctx.bundleCodeDir}/libs/arm64/libaxonhub_core.so`;
    const dataDir = ctx.filesDir;
    const importUrl = (AppStorage.get('importUrl') as string) || '';
    try {
      const res = native.axonHubStart(lib, dataDir, PORT, importUrl);
      hilog.info(0x1234, 'AxonHub', 'start=%{public}s importUrl=%{public}s data=%{public}s', res, importUrl, dataDir);
      this.status = importUrl ? `正在导入配置并启动... (${res})` : `AxonHub 启动中... (${res})`;
      this.checkHealth();
    } catch (e) {
      const msg = JSON.stringify(e);
      hilog.error(0x1234, 'AxonHub', 'start error=%{public}s', msg);
      this.status = `启动失败: ${msg}`;
    }
  }

  checkHealth(): void {
    const req = http.createHttp();
    req.request(`http://127.0.0.1:${PORT}/health`, {
      method: http.RequestMethod.GET,
      connectTimeout: 1000,
      readTimeout: 1000,
      expectDataType: http.HttpDataType.STRING
    }).then((resp: http.HttpResponse) => {
      req.destroy();
      if (resp.responseCode === 200) {
        hilog.info(0x1234, 'AxonHub', 'health ok: %{public}s', String(resp.result));
        this.status = '运行中';
        this.ready = true;
      } else {
        this.schedulePoll();
      }
    }).catch(() => {
      req.destroy();
      this.schedulePoll();
    });
  }

  schedulePoll(): void {
    this.attempts++;
    if (this.attempts > 100) {
      this.status = '启动超时，请查看日志';
      return;
    }
    setTimeout(() => this.checkHealth(), 400);
  }

  build() {
    Stack() {
      if (this.ready) {
        Web({ src: `http://127.0.0.1:${PORT}/channels`, controller: this.controller })
          .width('100%')
          .height('100%')
          .javaScriptAccess(true)
          .domStorageAccess(true)
          .onErrorReceive((event) => {
            hilog.error(0x1234, 'AxonHub', 'web error: %{public}s', event.error.getErrorInfo());
          })
      } else {
        Column({ space: 12 }) {
          Text('AxonHub')
            .fontSize(28)
            .fontWeight(FontWeight.Bold)
          Text(this.status)
            .fontSize(15)
            .fontColor('#666666')
        }
        .width('100%')
        .height('100%')
        .justifyContent(FlexAlign.Center)
      }
    }
    .width('100%')
    .height('100%')
  }
}
