import { http } from '@kit.NetworkKit';
import { fileIo as fs } from '@kit.CoreFileKit';
import { BusinessError } from '@kit.BasicServicesKit';

export interface CoreLike {
  callAsync(request: string): Promise<string>;
  appSupportDir: string;
}

export interface DownloadPlaybackOptions {
  id: string;
  token: string;
  sourceUrl: string;
  title: string;
  kind: string;
  ext: string;
  length: number;
  validator: string;
  onDemand: boolean;
}

export interface DownloadProgress {
  ready: number;
  total: number;
  bytes: number;
  idle: boolean;
}

export interface HlsPart {
  url?: string;
  key?: string;
  iv?: string;
  duration?: number;
  sequence?: number;
  boundary?: boolean;
}

interface HlsPlan {
  parts?: HlsPart[];
  nested?: boolean;
  split?: number;
  fragmented?: boolean;
  live?: boolean;
}

interface PreviewOpenResponse {
  url?: string;
  error?: string;
  errorCode?: string;
}

interface PreviewStep {
  index?: number;
  jobs?: number[];
  idle?: boolean;
  count?: number;
  cached?: number;
  readyCount?: number;
  error?: string;
  errorCode?: string;
}

const BLOCK_SIZE: number = 1048576;

export class DownloadPlayback {
  private core: CoreLike;
  private id: string;
  private token: string;
  private sourceUrl: string;
  private title: string;
  private kind: string;
  private ext: string;
  private length: number;
  private validator: string;
  private onDemand: boolean;

  private endpoint: string = '';
  private plan: Record<string, Object> | null = null;
  private parts: HlsPart[] = [];
  private nested: boolean = true;
  private opened: boolean = false;
  private cancelled: boolean = false;
  private saveRequested: boolean = false;
  private saveSent: boolean = false;
  private downloadedBytes: number = 0;
  private progress: DownloadProgress = { ready: 0, total: 0, bytes: 0, idle: true };
  private static activeLoop: DownloadPlayback | null = null;

  lastError: string = '';

  constructor(core: CoreLike, options: DownloadPlaybackOptions) {
    this.core = core;
    this.id = options.id;
    this.token = options.token;
    this.sourceUrl = options.sourceUrl;
    this.title = options.title;
    this.kind = options.kind;
    this.ext = options.ext;
    this.length = options.length;
    this.validator = options.validator;
    this.onDemand = options.onDemand;
  }

  getProgress(): DownloadProgress {
    return this.progress;
  }

  getEndpoint(): string {
    return this.endpoint;
  }

  isOpen(): boolean {
    return this.opened;
  }

  requestSave(): void {
    this.saveRequested = true;
  }

  async open(): Promise<boolean> {
    this.lastError = '';
    const incoming = this.core.appSupportDir + '/incoming';
    try {
      fs.mkdirSync(incoming);
    } catch (e) {
    }
    let request: Record<string, Object>;
    if (this.kind === 'direct') {
      request = {
        'op': 'previewOpen',
        'id': this.id,
        'token': this.token,
        'onDemand': this.onDemand,
        'length': this.length,
        'ext': this.ext,
        'source': this.sourceUrl,
        'validator': this.validator
      };
    } else {
      const plan = this.plan;
      if (plan === null) {
        this.lastError = 'hls_plan_missing';
        return false;
      }
      request = {
        'op': 'previewOpen',
        'id': this.id,
        'token': this.token,
        'onDemand': this.onDemand,
        'plan': plan
      };
      if (this.nested) {
        try {
          fs.mkdirSync(incoming + '/' + this.id + '.parts');
        } catch (e) {
        }
      }
    }
    try {
      const raw = await this.core.callAsync(JSON.stringify(request));
      const response: PreviewOpenResponse = JSON.parse(raw);
      if (response.error !== undefined || response.errorCode !== undefined) {
        this.lastError = response.errorCode !== undefined ? response.errorCode : 'open_failed';
        return false;
      }
      const url = response.url !== undefined ? response.url : '';
      if (url === '') {
        this.lastError = 'open_failed';
        return false;
      }
      this.endpoint = url;
      this.opened = true;
      return true;
    } catch (e) {
      this.lastError = 'open_exception';
      return false;
    }
  }

  async runHlsPlan(plan: Record<string, Object>): Promise<boolean> {
    if (plan['nested'] === undefined) {
      plan['nested'] = true;
    }
    this.plan = plan;
    const typed: HlsPlan = JSON.parse(JSON.stringify(plan));
    this.parts = typed.parts !== undefined ? typed.parts : [];
    this.nested = typed.nested !== undefined ? typed.nested : true;
    if (this.parts.length === 0) {
      this.lastError = 'hls_plan_missing';
      return false;
    }
    return this.open();
  }

  async loop(): Promise<void> {
    if (!this.opened) {
      return;
    }
    if (DownloadPlayback.activeLoop !== null && DownloadPlayback.activeLoop !== this) {
      this.lastError = 'another_session';
      return;
    }
    DownloadPlayback.activeLoop = this;
    this.cancelled = false;
    if (this.kind !== 'direct' && this.parts.length === 0) {
      const plan = this.plan;
      if (plan !== null) {
        const typed: HlsPlan = JSON.parse(JSON.stringify(plan));
        this.parts = typed.parts !== undefined ? typed.parts : [];
        this.nested = typed.nested !== undefined ? typed.nested : true;
      }
    }
    let acks: number[] = [];
    let toFetch: number[] = [];
    try {
      while (!this.cancelled) {
        const live = this.onDemand && !this.saveSent;
        const parallel = this.kind !== 'direct' && !live;
        if (acks.length === 0 && toFetch.length === 0) {
          const save = this.onDemand && this.saveRequested && !this.saveSent;
          const step = await this.next(-1, save, parallel);
          if (step === null) {
            break;
          }
          if (save) {
            this.saveSent = true;
          }
          this.applyProgress(step);
          const jobs = step.jobs !== undefined ? step.jobs : [];
          for (let i = 0; i < jobs.length; i++) {
            toFetch.push(jobs[i]);
          }
          const idle = step.idle !== undefined ? step.idle : false;
          if (idle) {
            if (this.onDemand && !this.saveRequested) {
              continue;
            }
            if (toFetch.length === 0) {
              break;
            }
          }
          if (toFetch.length === 0) {
            break;
          }
        }
        const batch = toFetch;
        toFetch = [];
        const ok = await this.fetchBatch(batch, parallel);
        if (this.cancelled) {
          break;
        }
        if (!ok) {
          if (this.lastError === '') {
            this.lastError = 'transfer_failed';
          }
          break;
        }
        for (let i = 0; i < batch.length; i++) {
          acks.push(batch[i]);
        }
        while (acks.length > 0 && !this.cancelled) {
          const index = acks[0];
          acks.splice(0, 1);
          const step = await this.next(index, false, parallel);
          if (step === null) {
            acks = [];
            toFetch = [];
            break;
          }
          this.applyProgress(step);
          const jobs = step.jobs !== undefined ? step.jobs : [];
          for (let i = 0; i < jobs.length; i++) {
            toFetch.push(jobs[i]);
          }
        }
      }
    } finally {
      DownloadPlayback.activeLoop = null;
    }
  }

  async cancel(): Promise<void> {
    this.cancelled = true;
    this.saveRequested = false;
    const request: Record<string, Object> = { 'op': 'previewClose', 'token': this.token };
    try {
      await this.core.callAsync(JSON.stringify(request));
    } catch (e) {
    }
    this.opened = false;
    this.endpoint = '';
    this.progress.idle = true;
    await this.reportStatus('paused');
  }

  async finish(): Promise<boolean> {
    if (this.progress.total > 0 && this.progress.ready < this.progress.total) {
      this.lastError = 'incomplete';
      return false;
    }
    if (this.kind !== 'hls') {
      return true;
    }
    const plan = this.plan;
    if (plan === null) {
      this.lastError = 'hls_plan_missing';
      return false;
    }
    const request: Record<string, Object> = {
      'op': 'merge',
      'id': this.id,
      'plan': plan,
      'preview': true
    };
    try {
      const raw = await this.core.callAsync(JSON.stringify(request));
      const response: PreviewOpenResponse = JSON.parse(raw);
      if (response.error !== undefined || response.errorCode !== undefined) {
        this.lastError = response.errorCode !== undefined ? response.errorCode : 'merge_failed';
        return false;
      }
      this.progress.idle = true;
      return true;
    } catch (e) {
      this.lastError = 'merge_exception';
      return false;
    }
  }

  private async next(done: number, save: boolean, parallel: boolean): Promise<PreviewStep | null> {
    const request: Record<string, Object> = {
      'op': 'previewNext',
      'token': this.token,
      'done': done,
      'save': save,
      'wait': this.onDemand,
      'parallel': parallel
    };
    try {
      const raw = await this.core.callAsync(JSON.stringify(request));
      const step: PreviewStep = JSON.parse(raw);
      if (step.error !== undefined || step.errorCode !== undefined) {
        this.lastError = step.errorCode !== undefined ? step.errorCode : 'next_failed';
        return null;
      }
      return step;
    } catch (e) {
      this.lastError = 'next_exception';
      return null;
    }
  }

  private applyProgress(step: PreviewStep): void {
    const ready = step.readyCount !== undefined ? step.readyCount : this.progress.ready;
    const total = step.count !== undefined ? step.count : this.progress.total;
    const cached = step.cached !== undefined ? step.cached : 0;
    const idle = step.idle !== undefined ? step.idle : false;
    this.progress.ready = ready;
    this.progress.total = total;
    this.progress.bytes = cached > this.downloadedBytes ? cached : this.downloadedBytes;
    this.progress.idle = idle;
  }

  private async fetchBatch(indices: number[], parallel: boolean): Promise<boolean> {
    if (parallel) {
      const tasks: Promise<boolean>[] = [];
      for (let i = 0; i < indices.length; i++) {
        tasks.push(this.fetchIndex(indices[i]));
      }
      const results: boolean[] = await Promise.all(tasks);
      for (let i = 0; i < results.length; i++) {
        if (!results[i]) {
          return false;
        }
      }
      return true;
    }
    for (let i = 0; i < indices.length; i++) {
      if (this.cancelled) {
        return false;
      }
      const ok = await this.fetchIndex(indices[i]);
      if (!ok) {
        return false;
      }
    }
    return true;
  }

  private async fetchIndex(index: number): Promise<boolean> {
    if (this.kind === 'direct') {
      const start = index * BLOCK_SIZE;
      const remaining = this.length - start;
      if (remaining <= 0) {
        this.lastError = 'block_range';
        return false;
      }
      const count = remaining < BLOCK_SIZE ? remaining : BLOCK_SIZE;
      const end = start + count - 1;
      const path = this.core.appSupportDir + '/incoming/' + this.id + '.block';
      const bytes = await this.fetchToFile(this.sourceUrl, path, 'bytes=' + start + '-' + end, true);
      if (bytes !== count) {
        this.lastError = 'block_failed';
        return false;
      }
      return true;
    }
    if (index < 0 || index >= this.parts.length) {
      this.lastError = 'segment_index';
      return false;
    }
    const part = this.parts[index];
    const ref = part.url !== undefined ? part.url : '';
    if (ref === '') {
      this.lastError = 'segment_url';
      return false;
    }
    const url = this.resolveUrl(ref);
    const incoming = this.core.appSupportDir + '/incoming';
    const path = this.nested
      ? incoming + '/' + this.id + '.parts/' + index
      : incoming + '/' + this.id + '.' + index;
    const bytes = await this.fetchToFile(url, path, '', false);
    if (bytes <= 0) {
      this.lastError = 'segment_failed';
      return false;
    }
    const keyRef = part.key !== undefined ? part.key : '';
    if (keyRef !== '') {
      const keyUrl = this.resolveUrl(keyRef);
      const keyBytes = await this.fetchToFile(keyUrl, path + '.key', '', false);
      if (keyBytes !== 16) {
        this.lastError = 'key_failed';
        return false;
      }
    }
    return true;
  }

  private fetchToFile(url: string, path: string, range: string, requirePartial: boolean): Promise<number> {
    return new Promise<number>((resolve: (value: number) => void) => {
      let settled = false;
      let ended = false;
      let fd = -1;
      let received = 0;
      try {
        fd = fs.openSync(path, fs.OpenMode.CREATE | fs.OpenMode.WRITE_ONLY | fs.OpenMode.TRUNC).fd;
      } catch (e) {
        resolve(-1);
        return;
      }
      const client = http.createHttp();
      const finish = (ok: boolean): void => {
        if (settled) {
          return;
        }
        settled = true;
        try {
          fs.closeSync(fd);
        } catch (e) {
        }
        try {
          client.destroy();
        } catch (e) {
        }
        if (ok) {
          this.downloadedBytes += received;
          resolve(received);
          return;
        }
        try {
          fs.unlinkSync(path);
        } catch (e) {
        }
        resolve(-1);
      };
      client.on('dataReceive', (chunk: ArrayBuffer) => {
        if (this.cancelled) {
          finish(false);
          return;
        }
        try {
          fs.writeSync(fd, chunk);
        } catch (e) {
          finish(false);
          return;
        }
        received += chunk.byteLength;
      });
      client.on('dataEnd', () => {
        ended = true;
        if (!requirePartial) {
          finish(true);
        }
      });
      const header: Record<string, string> = { 'Accept-Encoding': 'identity' };
      if (range !== '') {
        header['Range'] = range;
      }
      const options: http.HttpRequestOptions = {
        method: http.RequestMethod.GET,
        expectDataType: http.HttpDataType.ARRAY_BUFFER,
        connectTimeout: 15000,
        readTimeout: 20000,
        header: header
      };
      client.requestInStream(url, options, (err: BusinessError, responseCode: number) => {
        if (err) {
          finish(false);
          return;
        }
        const good = requirePartial ? responseCode === 206 : (responseCode >= 200 && responseCode < 300);
        if (!good) {
          finish(false);
          return;
        }
        if (ended) {
          finish(true);
        }
      });
    });
  }

  private resolveUrl(ref: string): string {
    if (ref === '') {
      return '';
    }
    if (ref.indexOf('://') >= 0) {
      return ref;
    }
    const base = this.sourceUrl;
    const schemeEnd = base.indexOf('://');
    if (schemeEnd < 0) {
      return ref;
    }
    const afterScheme = schemeEnd + 3;
    const pathStart = base.indexOf('/', afterScheme);
    const queryStart = base.indexOf('?', afterScheme);
    let originEnd = base.length;
    if (pathStart >= 0) {
      originEnd = pathStart;
    }
    if (queryStart >= 0 && queryStart < originEnd) {
      originEnd = queryStart;
    }
    const origin = base.substring(0, originEnd);
    if (ref.startsWith('//')) {
      return base.substring(0, schemeEnd + 1) + ref;
    }
    if (ref.startsWith('/')) {
      return origin + ref;
    }
    let path = pathStart >= 0 ? base.substring(pathStart) : '/';
    const q = path.indexOf('?');
    if (q >= 0) {
      path = path.substring(0, q);
    }
    const hash = path.indexOf('#');
    if (hash >= 0) {
      path = path.substring(0, hash);
    }
    const slash = path.lastIndexOf('/');
    const dir = slash >= 0 ? path.substring(0, slash + 1) : '/';
    return origin + dir + ref;
  }

  private async reportStatus(status: string): Promise<void> {
    if (this.onDemand && !this.saveSent) {
      return;
    }
    const request: Record<string, Object> = {
      'op': 'task',
      'id': this.id,
      'url': this.sourceUrl,
      'title': this.title,
      'kind': this.kind,
      'status': status,
      'bytes': this.progress.bytes,
      'total': this.progress.total,
      'segments': this.progress.ready,
      'count': this.progress.total
    };
    try {
      await this.core.callAsync(JSON.stringify(request));
    } catch (e) {
    }
  }
}
