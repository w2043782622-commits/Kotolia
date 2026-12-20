// EntryAbility - HarmonyOS application entry point

import { AbilityConstant, UIAbility, Want } from '@kit.AbilityKit';
import { window } from '@kit.ArkUI';
import { LibraryStore } from '../model/LibraryStore';
import { CoreClient } from '../core/CoreClient';

export default class EntryAbility extends UIAbility {
  libraryStore: LibraryStore = new LibraryStore();

  onCreate(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // Initialize core client with app support directory
    const appSupportDir = this.context.filesDir;
    CoreClient.getInstance().setAppSupportDir(appSupportDir);

    // Initialize library store
    this.libraryStore.startDiagnostics();

    // Handle video intent
    if (want.action === 'action.view' && want.uri) {
      this.libraryStore.importVideo(want.uri);
    }
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        console.error('Failed to load content. Cause: ' + JSON.stringify(err));
        return;
      }
      console.info('Succeeded in loading content.');
    });
  }

  onDestroy(): void {
    // Clean up resources
  }

  onNewWant(want: Want, launchParam: AbilityConstant.LaunchParam): void {
    // Handle new intent (e.g., opening another video)
    if (want.action === 'action.view' && want.uri) {
      this.libraryStore.importVideo(want.uri);
    }
  }
}