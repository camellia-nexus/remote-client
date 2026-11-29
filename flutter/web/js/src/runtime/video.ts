import { Logger } from '../core/logger.ts';

export type CodecType = 'vp8' | 'vp9' | 'av1' | 'h264' | 'h265';
export type DecodingSupport = {
  vp8: boolean;
  vp9: boolean;
  av1: boolean;
  h264: boolean;
  h265: boolean;
};

type DecodeInput = {
  codec: CodecType;
  display: number;
  data: Uint8Array;
  key: boolean;
  pts?: number | string;
};

type RgbaSink = (
  display: number,
  rgba: Uint8Array,
  width: number,
  height: number
) => void;
type DecodedFrameSink = (
  display: number,
  width: number,
  height: number,
  count: number,
  windowMs: number
) => void;
type NeedRefreshSink = (display: number) => void;

type Canvas2dContext = CanvasRenderingContext2D | OffscreenCanvasRenderingContext2D;
type DirectCanvasContext = CanvasRenderingContext2D;
type DisplayPerf = {
  avgRenderMs: number;
  consecutiveSlowRenders: number;
  droppedBackpressure: number;
  droppedStale: number;
};
type WorkerFrameMessage = {
  type: 'frame';
  display: number;
  width: number;
  height: number;
  avgRenderMs?: number;
  consecutiveSlowRenders?: number;
  droppedBackpressure?: number;
  droppedStale?: number;
  submittedFrames: number;
  submitWindowMs: number;
};
type WorkerReadyMessage = {
  type: 'ready';
  canDecode: boolean;
  reason?: string;
};
type WorkerLogMessage = {
  type: 'log';
  level: 'warn' | 'error';
  message: string;
};
type WorkerNeedRefreshMessage = {
  type: 'need_refresh';
  display: number;
  overloaded?: boolean;
};
type WorkerSetActiveDisplayMessage = {
  type: 'set_active_display';
  display: number;
  reset?: boolean;
};
export type WorkerAckMessage = {
  type: 'ack';
  display: number;
  bytes: number;
  dropped?: boolean;
};

type WorkerMessage =
  | WorkerReadyMessage
  | WorkerFrameMessage
  | WorkerNeedRefreshMessage
  | WorkerLogMessage
  | WorkerAckMessage;
type WorkerMode = 'module' | 'classic';
type RenderQualityProfile = {
  dprCapDefault: number;
  dprCapFullHd: number;
  dprCapQhd: number;
  dprCapMediumLoad: number;
  dprCapHeavyLoad: number;
  pixelBudgetDefault: number;
  pixelBudgetQhd: number;
};
type AdaptiveRenderScaleBounds = {
  minBudgetScale: number;
  maxBudgetScale: number;
  minDprScale: number;
  maxDprScale: number;
};
type AdaptiveRenderState = {
  budgetScale: number;
  dprScale: number;
  lastAdjustMs: number;
  lastEvalMs: number;
  lastBackpressureDrops: number;
  lastStaleDrops: number;
  stressEma: number;
  badWindows: number;
  goodWindows: number;
  pendingDownscaleConfirmations: number;
};
type DisplayGeometry = {
  width: number;
  height: number;
};
type OgvFramePlane = {
  bytes: Uint8Array;
  stride: number;
};
type OgvFrameFormat = {
  width: number;
  height: number;
  chromaWidth: number;
  chromaHeight: number;
  cropLeft: number;
  cropTop: number;
  cropWidth: number;
  cropHeight: number;
  displayWidth: number;
  displayHeight: number;
};
type OgvFrameBuffer = {
  format: OgvFrameFormat;
  y: OgvFramePlane;
  u: OgvFramePlane;
  v: OgvFramePlane;
};
type OgvDecoderModule = {
  init: (done: () => void) => void;
  processFrame: (data: ArrayBuffer, done: (ok: boolean) => void) => void;
  close: () => void;
  frameBuffer: OgvFrameBuffer | null;
  recycleFrame?: (frame: OgvFrameBuffer) => void;
};
type SoftwareDecoderConfig = {
  globalName: 'OGVDecoderVideoVP8W' | 'OGVDecoderVideoVP9W' | 'OGVDecoderVideoAV1W';
  scriptName:
    | 'ogv-decoder-video-vp8-wasm.js'
    | 'ogv-decoder-video-vp9-wasm.js'
    | 'ogv-decoder-video-av1-wasm.js';
};
export type SoftwareDecoderFactory = (options?: {
  locateFile?: (path: string, prefix?: string) => string;
}) => PromiseLike<OgvDecoderModule>;

export type SoftwareDecoderGlobals = Partial<
  Record<
    SoftwareDecoderConfig['globalName'],
    SoftwareDecoderFactory | PromiseLike<OgvDecoderModule>
  >
>;

const CODEC_CONFIG: Record<CodecType, string[]> = {
  vp8: ['vp8'],
  vp9: ['vp09.00.10.08'],
  av1: ['av01.0.08M.08', 'av01.0.04M.08'],
  h264: ['avc1.42E01E', 'avc1.4D401E', 'avc1.64001F'],
  h265: [
    'hvc1.1.6.L93.B0',
    'hvc1.1.6.L120.B0',
    'hev1.1.6.L93.B0',
    'hev1.1.6.L120.B0'
  ]
};
const SOFTWARE_DECODER_CONFIG: Partial<Record<CodecType, SoftwareDecoderConfig>> = {
  vp8: {
    globalName: 'OGVDecoderVideoVP8W',
    scriptName: 'ogv-decoder-video-vp8-wasm.js'
  },
  vp9: {
    globalName: 'OGVDecoderVideoVP9W',
    scriptName: 'ogv-decoder-video-vp9-wasm.js'
  },
  av1: {
    globalName: 'OGVDecoderVideoAV1W',
    scriptName: 'ogv-decoder-video-av1-wasm.js'
  }
};
const SOFTWARE_DECODER_AVAILABILITY = new Map<CodecType, Promise<boolean>>();
const SOFTWARE_DECODER_SCRIPT_QUEUES = new Map<CodecType, Promise<void>>();
const SOFTWARE_DECODER_LOAD_TIMEOUT_MS = 15_000;

const RENDER_PROFILE: RenderQualityProfile = {
  dprCapDefault: 2.05,
  dprCapFullHd: 1.75,
  dprCapQhd: 1.4,
  dprCapMediumLoad: 1.55,
  dprCapHeavyLoad: 1.25,
  pixelBudgetDefault: 2880 * 1620,
  pixelBudgetQhd: 2560 * 1440
};
const ADAPTIVE_RENDER_SCALE_BOUNDS: AdaptiveRenderScaleBounds = {
  minBudgetScale: 0.62,
  maxBudgetScale: 1.45,
  minDprScale: 0.75,
  maxDprScale: 1.28
};
const ADAPTIVE_RENDER_STARTUP_GRACE_MS = 3600;
const ADAPTIVE_EVAL_MIN_INTERVAL_MS = 1100;
const ADAPTIVE_DECREASE_COOLDOWN_MS = 1600;
const ADAPTIVE_INCREASE_COOLDOWN_MS = 5200;
const ADAPTIVE_RECOVERY_COOLDOWN_MS = 8600;
const ADAPTIVE_DECREASE_CONFIRMATION_COUNT = 2;

export const MAX_WORKER_IN_FLIGHT_FRAMES = 8;
export const MAX_WORKER_IN_FLIGHT_BYTES = 4 * 1024 * 1024;
export const MAX_PENDING_SOFTWARE_FRAMES = 8;
export const MAX_PENDING_SOFTWARE_BYTES = 4 * 1024 * 1024;
export const MAX_SOFTWARE_DECODER_QUEUE_FRAMES = 4;
export const MAX_SOFTWARE_DECODER_QUEUE_BYTES = 2 * 1024 * 1024;
export const MAX_PENDING_WEBCODECS_FRAMES = 8;
export const MAX_PENDING_WEBCODECS_BYTES = 4 * 1024 * 1024;

export class VideoPipeline {
  private readonly logger = new Logger('video');
  private generation = 0;
  private decoderOverloaded = new Set<number>();
  private isClosed = false;
  private workerInFlightFrames = 0;
  private readonly workerNeedsKeyFrame = new Set<string>();
  private workerInFlightBytes = 0;
  private readonly decoders = new Map<string, VideoDecoder>();
  private readonly softwareDecoders = new Map<string, Promise<SoftwareDecoder>>();
  private readonly decoderConfigCache = new Map<CodecType, VideoDecoderConfig>();
  private readonly decoderBooting = new Map<string, Promise<void>>();
  private readonly pendingDecodeInputs = new Map<string, DecodeInput[]>();
  private readonly pendingDecodeBytes = new Map<string, number>();
  private readonly pendingSoftwareInputs = new Map<string, DecodeInput[]>();
  private readonly pendingSoftwareBytes = new Map<string, number>();
  private readonly softwarePumps = new Map<string, Promise<void>>();
  private readonly decoderNeedsKeyFrame = new Map<string, boolean>();
  private readonly decoderLastPts = new Map<string, number>();
  private readonly needRefreshLastSentAt = new Map<string, number>();
  private readonly canvases = new Map<number, OffscreenCanvas | HTMLCanvasElement>();
  private readonly contexts = new Map<number, Canvas2dContext>();
  private readonly softwareSourceCanvases = new Map<number, OffscreenCanvas | HTMLCanvasElement>();
  private readonly pendingFrames = new Map<number, VideoFrame>();
  private readonly renderScheduled = new Set<number>();
  private readonly displayPerf = new Map<number, DisplayPerf>();
  private readonly adaptiveRenderState = new Map<number, AdaptiveRenderState>();
  private readonly adaptiveStartupUntil = new Map<number, number>();
  private readonly notifiedFrameSize = new Map<number, string>();
  private readonly lastFrameRenderedAt = new Map<number, number>();
  private readonly displayGeometries = new Map<number, DisplayGeometry>();
  private readonly sink: RgbaSink;
  private readonly onFrameDecoded?: DecodedFrameSink;
  private readonly onNeedRefresh?: NeedRefreshSink;
  private lastDecodeErrorLogMs = 0;
  private suppressedDecodeErrorCount = 0;
  private lastDecoderErrorLogMs = 0;
  private suppressedDecoderErrorCount = 0;
  private lastQueueOverflowLogMs = 0;
  private directSurfaceElementId = '';
  private directSurfaceHost: HTMLElement | null = null;
  private directSurfaceCanvas: HTMLCanvasElement | null = null;
  private directSurfaceContext: DirectCanvasContext | null = null;
  private directSurfaceResizeObserver: ResizeObserver | null = null;
  private directSurfaceWindowResizeListener: EventListener | null = null;
  private directSurfaceViewportResizeListener: EventListener | null = null;
  private directSurfaceActiveDisplay = 0;
  private directSurfaceCssWidth = 0;
  private directSurfaceCssHeight = 0;
  private directSurfaceNativeDpr = 1;
  private directSurfaceDpr = 1;
  private directSurfaceSourceWidth = 0;
  private directSurfaceSourceHeight = 0;
  private directSurfaceBackingWidth = 0;
  private directSurfaceBackingHeight = 0;
  private directSurfaceLastMeasureMs = 0;
  private directSurfaceViewportChanged = false;
  private directSurfaceViewportSyncHandle: number | undefined;
  private directSurfaceRecoveryTimer: number | undefined;
  private directSurfaceHardRecoveryTimer: number | undefined;
  private directSurfaceRecoveryDisplay: number | null = null;
  private directSurfaceRecoveryRequestedAt = 0;
  private readonly workerSupported: boolean;
  private worker: Worker | null = null;
  private workerReady = false;
  private workerSurfaceAttached = false;
  private workerUnavailable = false;
  private directSurfaceUseWorker = false;
  private workerMode: WorkerMode | null = null;
  private workerInitTimer: number | undefined;
  private workerFallbackTried = false;
  private workerDecodeFailureWindowStart = 0;
  private workerDecodeFailureCount = 0;
  private activeDisplay: number | null = null;

  constructor(
    sink: RgbaSink,
    onFrameDecoded?: DecodedFrameSink,
    onNeedRefresh?: NeedRefreshSink
  ) {
    this.sink = sink;
    this.onFrameDecoded = onFrameDecoded;
    this.onNeedRefresh = onNeedRefresh;
    this.workerSupported = canUseVideoWorker();
  }

  attachSurface(elementId: string): void {
    const normalized = elementId.trim();
    if (!normalized) {
      return;
    }
    if (this.directSurfaceElementId === normalized && this.directSurfaceHost) {
      return;
    }
    this.releaseDirectSurface();
    this.directSurfaceElementId = normalized;
  }

  detachSurface(elementId?: string): void {
    const normalized = String(elementId ?? '').trim();
    if (normalized && normalized !== this.directSurfaceElementId) {
      return;
    }
    this.releaseDirectSurface();
    this.directSurfaceElementId = '';
  }

  takeDecoderOverload(): ReadonlySet<number> {
    const overloaded = this.decoderOverloaded;
    this.decoderOverloaded = new Set();
    return overloaded;
  }

  getGeneration(): number {
    return this.generation;
  }

  isPipelineClosed(): boolean {
    return this.isClosed;
  }

  getWorkerInFlightFrames(): number {
    return this.workerInFlightFrames;
  }

  getWorkerInFlightBytes(): number {
    return this.workerInFlightBytes;
  }

  getPendingSoftwareFrames(key: string): number {
    return this.pendingSoftwareInputs.get(key)?.length ?? 0;
  }

  getPendingSoftwareBytes(key: string): number {
    return this.pendingSoftwareBytes.get(key) ?? 0;
  }

  getPendingDecodeFrames(key: string): number {
    return this.pendingDecodeInputs.get(key)?.length ?? 0;
  }

  getPendingDecodeBytes(key: string): number {
    return this.pendingDecodeBytes.get(key) ?? 0;
  }

  decode(input: DecodeInput): void {
    if (this.isClosed) {
      return;
    }
    if (!this.isActiveDisplay(input.display)) {
      return;
    }
    if (this.isSoftwareBackedCodec(input.codec) && this.directSurfaceUseWorker) {
      this.detachSurfaceFromWorker(true);
    }
    if (this.sendDecodeToWorker(input)) {
      return;
    }
    if (typeof VideoDecoder === 'undefined') {
      this.decodeWithSoftwareFallback(input);
      return;
    }
    const key = this.decoderKey(input.display, input.codec);
    const decoder = this.decoders.get(key);
    if (decoder) {
      this.decodeWithDecoder(decoder, input);
      return;
    }
    this.enqueuePendingDecodeInput(key, input);
    if (this.decoderBooting.has(key)) {
      return;
    }
    const currentGen = this.generation;
    const booting = this.ensureDecoder(input.codec, input.display, currentGen)
      .then((ready) => {
        if (this.generation !== currentGen || this.isClosed) {
          return;
        }
        const buffered = this.pendingDecodeInputs.get(key) ?? [];
        this.pendingDecodeInputs.delete(key);
        this.pendingDecodeBytes.delete(key);
        if (!ready) {
          for (const entry of buffered) {
            this.decodeWithSoftwareFallback(entry);
          }
          return;
        }
        if (!this.isActiveDisplay(input.display)) {
          try {
            ready.close();
          } catch {
            // ignore
          }
          this.decoders.delete(key);
          return;
        }
        for (const entry of buffered) {
          this.decodeWithDecoder(ready, entry);
        }
      })
      .catch((err) => {
        if (this.generation !== currentGen || this.isClosed) {
          return;
        }
        this.logger.error('Decoder bootstrap failed', err);
        this.pendingDecodeInputs.delete(key);
        this.pendingDecodeBytes.delete(key);
      })
      .finally(() => {
        if (this.decoderBooting.get(key) === booting) {
          this.decoderBooting.delete(key);
        }
      });
    this.decoderBooting.set(key, booting);
  }

  close(): void {
    this.generation++;
    this.isClosed = true;
    for (const decoder of this.decoders.values()) {
      try {
        decoder.close();
      } catch {
        // ignore
      }
    }
    for (const frame of this.pendingFrames.values()) {
      try {
        frame.close();
      } catch {
        // ignore
      }
    }
    this.decoders.clear();
    for (const decoder of this.softwareDecoders.values()) {
      void decoder.then((item) => item.close());
    }
    this.decoderBooting.clear();
    this.pendingDecodeInputs.clear();
    this.pendingDecodeBytes.clear();
    this.pendingSoftwareInputs.clear();
    this.pendingSoftwareBytes.clear();
    this.softwarePumps.clear();
    this.decoderNeedsKeyFrame.clear();
    this.decoderLastPts.clear();
    this.needRefreshLastSentAt.clear();
    this.decoderConfigCache.clear();
    this.softwareDecoders.clear();
    this.canvases.clear();
    this.contexts.clear();
    this.softwareSourceCanvases.clear();
    this.pendingFrames.clear();
    this.renderScheduled.clear();
    this.displayPerf.clear();
    this.decoderOverloaded.clear();
    this.adaptiveRenderState.clear();
    this.adaptiveStartupUntil.clear();
    this.displayGeometries.clear();
    this.notifiedFrameSize.clear();
    this.detachSurface();
    this.shutdownWorker();
  }

  setDisplayGeometries(displays: Array<{ width: number; height: number }>): void {
    const next = new Map<number, DisplayGeometry>();
    displays.forEach((display, index) => {
      const width = Math.max(1, Math.floor(Number(display.width) || 0));
      const height = Math.max(1, Math.floor(Number(display.height) || 0));
      if (width > 0 && height > 0) {
        next.set(index, { width, height });
      }
    });
    let changed = this.displayGeometries.size !== next.size;
    if (!changed) {
      for (const [index, value] of next.entries()) {
        const previous = this.displayGeometries.get(index);
        if (!previous || previous.width !== value.width || previous.height !== value.height) {
          changed = true;
          break;
        }
      }
    }
    if (!changed) {
      return;
    }
    this.displayGeometries.clear();
    next.forEach((value, index) => {
      this.displayGeometries.set(index, value);
    });
    this.measureDirectSurfaceHost(true);
    this.refreshDirectSurfaceSizing(true);
  }

  setActiveDisplay(display: number | null): void {
    const normalized = this.normalizeDisplay(display);
    const changed = normalized !== this.activeDisplay;
    this.activeDisplay = normalized;
    if (normalized !== null) {
      this.directSurfaceActiveDisplay = normalized;
    }
    if (changed) {
      this.generation++;
      this.clearInactiveDisplayState(normalized);
    }
    this.syncWorkerActiveDisplay(false);
  }

  switchDisplay(display: number): void {
    const normalized = this.normalizeDisplay(display);
    if (normalized === null) {
      return;
    }
    this.generation++;
    this.activeDisplay = normalized;
    this.directSurfaceActiveDisplay = normalized;
    this.clearInactiveDisplayState(normalized);
    this.resetDisplayState(normalized);
    this.syncWorkerActiveDisplay(true);
  }

  resetStream(displays: readonly number[]): void {
    this.generation++;
    for (const display of displays) {
      this.resetDisplayState(display);
    }
    this.shutdownWorker();
  }

  private async ensureDecoder(codec: CodecType, display: number, generation: number): Promise<VideoDecoder | null> {
    const key = this.decoderKey(display, codec);
    const existing = this.decoders.get(key);
    if (existing) {
      return existing;
    }
    this.clearDisplayCodecState(display, codec);
    const config = await this.pickConfig(codec);
    if (!config || generation !== this.generation || this.isClosed) {
      return null;
    }
    const decoder = new VideoDecoder({
      output: (frame) => this.handleFrame(display, frame),
      error: (err) => {
        this.decoderNeedsKeyFrame.set(key, true);
        this.needRefreshLastSentAt.delete(key);
        this.requestRefresh(display, key);
        this.logDecoderError(err);
      }
    });
    decoder.configure(config);
    this.decoderNeedsKeyFrame.set(key, true);
    this.needRefreshLastSentAt.delete(key);
    this.decoderLastPts.delete(key);
    this.decoders.set(key, decoder);
    return decoder;
  }

  private async pickConfig(codec: CodecType): Promise<VideoDecoderConfig | null> {
    const cached = this.decoderConfigCache.get(codec);
    if (cached) {
      return cached;
    }
    for (const candidate of CODEC_CONFIG[codec]) {
      try {
        const supported = await VideoDecoder.isConfigSupported({
          codec: candidate,
          optimizeForLatency: true,
          hardwareAcceleration: 'prefer-hardware'
        });
        if (supported.supported) {
          const picked = {
            codec:
              supported.config && typeof supported.config.codec === 'string'
                ? supported.config.codec
                : candidate,
            optimizeForLatency: true,
            hardwareAcceleration: 'prefer-hardware' as const
          };
          this.decoderConfigCache.set(codec, picked);
          return picked;
        }
      } catch (err) {
        this.logger.warn(`Hardware codec probe failed: ${candidate}`, err);
      }
      try {
        const supported = await VideoDecoder.isConfigSupported({
          codec: candidate,
          optimizeForLatency: true
        });
        if (supported.supported) {
          const picked = {
            codec:
              supported.config && typeof supported.config.codec === 'string'
                ? supported.config.codec
                : candidate,
            optimizeForLatency: true
          };
          this.decoderConfigCache.set(codec, picked);
          return picked;
        }
      } catch (err) {
        this.logger.warn(`Codec probe failed: ${candidate}`, err);
      }
    }
    this.logger.warn(`No supported codec found for ${codec}`);
    return null;
  }

  private decodeWithSoftwareFallback(input: DecodeInput): void {
    if (this.isClosed) {
      return;
    }
    if (!this.isActiveDisplay(input.display)) {
      return;
    }
    const key = this.decoderKey(input.display, input.codec);
    if (this.shouldWaitForKeyframe(key, input.display, input.key)) {
      return;
    }
    const inputBytes = input.data.byteLength;
    let queue = this.pendingSoftwareInputs.get(key);
    if (!queue) {
      queue = [];
      this.pendingSoftwareInputs.set(key, queue);
    }
    let currentBytes = this.pendingSoftwareBytes.get(key) ?? 0;

    if (input.key) {
      queue.length = 0;
      currentBytes = 0;
    }

    if (
      queue.length >= MAX_PENDING_SOFTWARE_FRAMES ||
      currentBytes + inputBytes > MAX_PENDING_SOFTWARE_BYTES
    ) {
      if (!input.key) {
        this.markDisplayBackpressureDrop(input.display);
        this.requestRefresh(input.display, key);
        return;
      }
      while (
        queue.length > 0 &&
        (queue.length >= MAX_PENDING_SOFTWARE_FRAMES ||
          currentBytes + inputBytes > MAX_PENDING_SOFTWARE_BYTES)
      ) {
        const dropped = queue.shift()!;
        currentBytes = Math.max(0, currentBytes - dropped.data.byteLength);
      }
    }

    queue.push(input);
    currentBytes += inputBytes;
    this.pendingSoftwareBytes.set(key, currentBytes);

    this.drainSoftwareQueue(key, input.display, input.codec);
  }

  private drainSoftwareQueue(key: string, display: number, codec: CodecType): void {
    if (this.softwarePumps.has(key)) {
      return;
    }
    const pumpGen = this.generation;
    let pump: Promise<void> | undefined;
    pump = (async () => {
      try {
        const softwareDecoder = await this.ensureSoftwareDecoder(codec, display);
        if (this.generation !== pumpGen || this.isClosed) {
          return;
        }
        if (!softwareDecoder) {
          this.logger.error(`No video decoder available for ${codec}`);
          this.pendingSoftwareInputs.delete(key);
          this.pendingSoftwareBytes.delete(key);
          this.decoderNeedsKeyFrame.set(key, true);
          this.needRefreshLastSentAt.delete(key);
          this.requestRefresh(display, key);
          return;
        }

        while (!this.isClosed && this.generation === pumpGen) {
          const queue = this.pendingSoftwareInputs.get(key);
          if (!queue || queue.length === 0) {
            break;
          }
          const item = queue.shift()!;
          const currentBytes = Math.max(
            0,
            (this.pendingSoftwareBytes.get(key) ?? 0) - item.data.byteLength
          );
          this.pendingSoftwareBytes.set(key, currentBytes);

          if (!this.isActiveDisplay(display)) {
            softwareDecoder.close();
            this.softwareDecoders.delete(key);
            this.pendingSoftwareInputs.delete(key);
            this.pendingSoftwareBytes.delete(key);
            return;
          }

          const ok = await softwareDecoder.decode(item);
          if (this.generation !== pumpGen || this.isClosed) {
            return;
          }
          if (!ok) {
            this.clearDisplayCodecState(display, codec);
            this.decoderNeedsKeyFrame.set(key, true);
            this.needRefreshLastSentAt.delete(key);
            this.requestRefresh(display, key);
            break;
          }
        }
      } finally {
        if (pump && this.softwarePumps.get(key) === pump) {
          this.softwarePumps.delete(key);
        }
      }
    })();
    this.softwarePumps.set(key, pump);
  }

  private async ensureSoftwareDecoder(
    codec: CodecType,
    display: number
  ): Promise<SoftwareDecoder | null> {
    if (!SOFTWARE_DECODER_CONFIG[codec]) {
      return null;
    }
    const key = this.decoderKey(display, codec);
    const existing = this.softwareDecoders.get(key);
    if (existing) {
      return existing;
    }
    this.clearDisplayCodecState(display, codec);
    this.decoderNeedsKeyFrame.set(key, true);
    this.needRefreshLastSentAt.delete(key);
    this.decoderLastPts.delete(key);
    const created = this.createSoftwareDecoder(codec, display);
    this.softwareDecoders.set(key, created);
    return created;
  }

  private async createSoftwareDecoder(
    codec: CodecType,
    display: number
  ): Promise<SoftwareDecoder> {
    const module = await instantiateSoftwareDecoder(codec);
    return new SoftwareDecoder(
      display,
      module,
      this.logger,
      (targetDisplay, rgba, width, height, displayWidth, displayHeight) =>
        this.renderSoftwareDecodedFrame(
          targetDisplay,
          rgba,
          width,
          height,
          displayWidth,
          displayHeight
        )
    );
  }

  private handleFrame(display: number, frame: VideoFrame): void {
    if (!this.isActiveDisplay(display)) {
      frame.close();
      return;
    }
    const old = this.pendingFrames.get(display);
    if (old) {
      this.markDisplayStaleDrop(display);
      old.close();
    }
    this.pendingFrames.set(display, frame);
    if (this.renderScheduled.has(display)) {
      return;
    }
    this.renderScheduled.add(display);
    this.scheduleRender(() => {
      this.renderScheduled.delete(display);
      const latest = this.pendingFrames.get(display);
      if (!latest) {
        return;
      }
      this.pendingFrames.delete(display);
      this.renderFrame(display, latest);
    });
  }

  private scheduleRender(cb: () => void): void {
    if (typeof requestAnimationFrame === 'function') {
      requestAnimationFrame(() => cb());
      return;
    }
    setTimeout(cb, 16);
  }

  private renderFrame(display: number, frame: VideoFrame): void {
    const start = nowMs();
    try {
      if (!this.isActiveDisplay(display)) {
        return;
      }
      const width = frame.displayWidth;
      const height = frame.displayHeight;
      if (width === 0 || height === 0) {
        return;
      }
      if (this.renderToDirectSurface(display, frame, width, height)) {
        this.notifyFrame(display, width, height);
        return;
      }
      const ctx = this.ensureContext(display, width, height);
      if (!ctx) {
        return;
      }
      ctx.drawImage(frame, 0, 0, width, height);
      const imageData = ctx.getImageData(0, 0, width, height);
      const rgba = new Uint8Array(
        imageData.data.buffer,
        imageData.data.byteOffset,
        imageData.data.byteLength
      );
      this.sink(display, rgba, width, height);
      this.notifyFrame(display, width, height);
    } catch (err) {
      this.logger.error('Failed to render video frame', err);
    } finally {
      this.recordRenderCost(display, nowMs() - start);
      frame.close();
    }
  }

  private notifyFrame(display: number, width: number, height: number, count = 1, windowMs = 0): void {
    this.lastFrameRenderedAt.set(display, Date.now());
    this.maybeCompleteDirectSurfaceRecovery(display);
    if (!this.adaptiveStartupUntil.has(display)) {
      this.adaptiveStartupUntil.set(display, Date.now() + ADAPTIVE_RENDER_STARTUP_GRACE_MS);
      const adaptive = this.getAdaptiveRenderState(display);
      adaptive.budgetScale = 1;
      adaptive.dprScale = 1;
      adaptive.lastAdjustMs = 0;
      adaptive.badWindows = 0;
      adaptive.goodWindows = 0;
      adaptive.pendingDownscaleConfirmations = 0;
    }
    const sizeKey = `${width}x${height}`;
    if (this.onFrameDecoded) {
      this.onFrameDecoded(display, width, height, count, windowMs);
    }
    if (this.notifiedFrameSize.get(display) === sizeKey) {
      return;
    }
    this.notifiedFrameSize.set(display, sizeKey);
    if (typeof window.onVideoFrame === 'function') {
      window.onVideoFrame(display, width, height);
    }
  }

  private ensureCanvas(
    display: number,
    width: number,
    height: number
  ): OffscreenCanvas | HTMLCanvasElement {
    const existing = this.canvases.get(display);
    if (existing) {
      if (existing.width !== width || existing.height !== height) {
        existing.width = width;
        existing.height = height;
      }
      return existing;
    }
    let canvas: OffscreenCanvas | HTMLCanvasElement;
    if (typeof OffscreenCanvas !== 'undefined') {
      canvas = new OffscreenCanvas(width, height);
    } else {
      const element = document.createElement('canvas');
      element.width = width;
      element.height = height;
      canvas = element;
    }
    this.canvases.set(display, canvas);
    return canvas;
  }

  private ensureContext(
    display: number,
    width: number,
    height: number
  ): Canvas2dContext | null {
    const canvas = this.ensureCanvas(display, width, height);
    const existing = this.contexts.get(display);
    if (existing) {
      return existing;
    }
    const ctx = canvas.getContext('2d', {
      alpha: false,
      desynchronized: true,
      willReadFrequently: true
    });
    if (!ctx || !isCanvas2dContext(ctx)) {
      return null;
    }
    ctx.imageSmoothingEnabled = false;
    this.contexts.set(display, ctx);
    return ctx;
  }

  private ensureSoftwareSourceCanvas(
    display: number,
    width: number,
    height: number
  ): OffscreenCanvas | HTMLCanvasElement {
    const existing = this.softwareSourceCanvases.get(display);
    if (existing) {
      if (existing.width !== width || existing.height !== height) {
        existing.width = width;
        existing.height = height;
      }
      return existing;
    }
    let canvas: OffscreenCanvas | HTMLCanvasElement;
    if (typeof OffscreenCanvas !== 'undefined') {
      canvas = new OffscreenCanvas(width, height);
    } else {
      const element = document.createElement('canvas');
      element.width = width;
      element.height = height;
      canvas = element;
    }
    this.softwareSourceCanvases.set(display, canvas);
    return canvas;
  }

  private renderSoftwareDecodedFrame(
    display: number,
    rgba: Uint8Array,
    width: number,
    height: number,
    displayWidth: number,
    displayHeight: number
  ): void {
    const start = nowMs();
    try {
      if (width <= 0 || height <= 0) {
        return;
      }
      const targetWidth = Math.max(1, displayWidth || width);
      const targetHeight = Math.max(1, displayHeight || height);
      if (
        this.renderSoftwareToDirectSurface(
          display,
          rgba,
          width,
          height,
          targetWidth,
          targetHeight
        )
      ) {
        this.notifyFrame(display, targetWidth, targetHeight);
        return;
      }
      if (targetWidth === width && targetHeight === height) {
        this.sink(display, rgba, width, height);
        this.notifyFrame(display, width, height);
        return;
      }
      const sourceCanvas = this.ensureSoftwareSourceCanvas(display, width, height);
      const sourceCtx = getCanvasContext(sourceCanvas);
      if (!sourceCtx) {
        return;
      }
      writeRgbaToCanvas(sourceCtx, width, height, rgba);
      const targetCtx = this.ensureContext(display, targetWidth, targetHeight);
      if (!targetCtx) {
        return;
      }
      applySamplingPolicy(targetCtx, width, height, targetWidth, targetHeight);
      targetCtx.clearRect(0, 0, targetWidth, targetHeight);
      targetCtx.drawImage(sourceCanvas, 0, 0, targetWidth, targetHeight);
      const imageData = targetCtx.getImageData(0, 0, targetWidth, targetHeight);
      const scaled = new Uint8Array(
        imageData.data.buffer,
        imageData.data.byteOffset,
        imageData.data.byteLength
      );
      this.sink(display, scaled, targetWidth, targetHeight);
      this.notifyFrame(display, targetWidth, targetHeight);
    } catch (err) {
      this.logger.error('Software video decode failed', err);
    } finally {
      this.recordRenderCost(display, nowMs() - start);
    }
  }

  private renderSoftwareToDirectSurface(
    display: number,
    rgba: Uint8Array,
    width: number,
    height: number,
    displayWidth: number,
    displayHeight: number
  ): boolean {
    const ctx = this.ensureDirectSurfaceContext(displayWidth, displayHeight);
    if (!ctx || !this.directSurfaceCanvas) {
      return false;
    }
    const sourceCanvas = this.ensureSoftwareSourceCanvas(display, width, height);
    const sourceCtx = getCanvasContext(sourceCanvas);
    if (!sourceCtx) {
      return false;
    }
    writeRgbaToCanvas(sourceCtx, width, height, rgba);
    applySamplingPolicy(
      ctx,
      width,
      height,
      this.directSurfaceCanvas.width,
      this.directSurfaceCanvas.height
    );
    ctx.clearRect(0, 0, this.directSurfaceCanvas.width, this.directSurfaceCanvas.height);
    ctx.drawImage(
      sourceCanvas,
      0,
      0,
      this.directSurfaceCanvas.width,
      this.directSurfaceCanvas.height
    );
    return true;
  }

  private renderToDirectSurface(
    display: number,
    frame: VideoFrame,
    width: number,
    height: number
  ): boolean {
    this.directSurfaceActiveDisplay = display;
    if (this.directSurfaceUseWorker) {
      return true;
    }
    const ctx = this.ensureDirectSurfaceContext(width, height);
    if (!ctx || !this.directSurfaceCanvas) {
      return false;
    }
    const canvas = this.directSurfaceCanvas;
    applySamplingPolicy(ctx, width, height, canvas.width, canvas.height);
    ctx.clearRect(0, 0, canvas.width, canvas.height);
    ctx.drawImage(frame, 0, 0, canvas.width, canvas.height);
    return true;
  }

  private ensureDirectSurfaceContext(
    sourceWidth: number,
    sourceHeight: number
  ): DirectCanvasContext | null {
    if (!this.directSurfaceElementId || typeof document === 'undefined') {
      return null;
    }
    if (
      !this.directSurfaceHost ||
      this.directSurfaceHost.id !== this.directSurfaceElementId ||
      !this.directSurfaceHost.isConnected
    ) {
      this.detachSurfaceFromWorker();
      const host = document.getElementById(this.directSurfaceElementId);
      if (!host) {
        return null;
      }
      this.directSurfaceHost = host;
      this.directSurfaceCanvas = null;
      this.directSurfaceContext = null;
      this.startDirectSurfaceObserver(host);
    }
    if (!this.directSurfaceHost) {
      return null;
    }
    this.directSurfaceSourceWidth = sourceWidth;
    this.directSurfaceSourceHeight = sourceHeight;
    if (!this.directSurfaceCanvas || !this.directSurfaceCanvas.isConnected) {
      const canvas = this.createDirectSurfaceCanvasElement();
      this.directSurfaceHost.textContent = '';
      this.directSurfaceHost.append(canvas);
      this.directSurfaceCanvas = canvas;
      this.directSurfaceContext = null;
      this.refreshDirectSurfaceSizing(true);
      if (this.tryAttachSurfaceToWorker(canvas)) {
        this.directSurfaceContext = null;
      }
    }
    if (!this.directSurfaceCanvas) {
      return null;
    }
    this.refreshDirectSurfaceSizing(false);
    if (this.directSurfaceUseWorker) {
      return null;
    }
    if (!this.directSurfaceContext) {
      const ctx = this.directSurfaceCanvas.getContext('2d', {
        alpha: false,
        desynchronized: true
      });
      if (!ctx || !isDirectCanvasContext(ctx)) {
        return null;
      }
      this.directSurfaceContext = ctx;
    }
    return this.directSurfaceContext;
  }

  private createDirectSurfaceCanvasElement(): HTMLCanvasElement {
    const canvas = document.createElement('canvas');
    canvas.style.width = '100%';
    canvas.style.height = '100%';
    canvas.style.display = 'block';
    canvas.style.pointerEvents = 'none';
    return canvas;
  }

  private releaseDirectSurface(): void {
    if (this.directSurfaceResizeObserver) {
      this.directSurfaceResizeObserver.disconnect();
      this.directSurfaceResizeObserver = null;
    }
    this.cancelDirectSurfaceViewportSync();
    this.detachDirectSurfaceViewportListeners();
    this.clearDirectSurfaceRecoveryTimers();
    if (this.directSurfaceCanvas && this.directSurfaceCanvas.isConnected) {
      this.directSurfaceCanvas.remove();
    }
    this.detachSurfaceFromWorker();
    this.directSurfaceHost = null;
    this.directSurfaceCanvas = null;
    this.directSurfaceContext = null;
    this.directSurfaceCssWidth = 0;
    this.directSurfaceCssHeight = 0;
    this.directSurfaceNativeDpr = 1;
    this.directSurfaceDpr = 1;
    this.directSurfaceSourceWidth = 0;
    this.directSurfaceSourceHeight = 0;
    this.directSurfaceBackingWidth = 0;
    this.directSurfaceBackingHeight = 0;
    this.directSurfaceLastMeasureMs = 0;
    this.directSurfaceViewportChanged = false;
    this.directSurfaceUseWorker = false;
    this.adaptiveStartupUntil.clear();
    this.lastFrameRenderedAt.clear();
    this.notifiedFrameSize.clear();
  }

  private startDirectSurfaceObserver(host: HTMLElement): void {
    if (this.directSurfaceResizeObserver) {
      this.directSurfaceResizeObserver.disconnect();
      this.directSurfaceResizeObserver = null;
    }
    this.cancelDirectSurfaceViewportSync();
    this.detachDirectSurfaceViewportListeners();
    if (typeof ResizeObserver !== 'undefined') {
      this.directSurfaceResizeObserver = new ResizeObserver(() => {
        this.scheduleDirectSurfaceViewportResize();
      });
      this.directSurfaceResizeObserver.observe(host);
    }
    this.attachDirectSurfaceViewportListeners();
    this.measureDirectSurfaceHost(true);
  }

  private attachDirectSurfaceViewportListeners(): void {
    if (typeof window === 'undefined') {
      return;
    }
    this.directSurfaceWindowResizeListener = (() => {
      this.scheduleDirectSurfaceViewportResize();
    }) as EventListener;
    window.addEventListener('resize', this.directSurfaceWindowResizeListener);
    if (!window.visualViewport) {
      return;
    }
    this.directSurfaceViewportResizeListener = (() => {
      this.scheduleDirectSurfaceViewportResize();
    }) as EventListener;
    window.visualViewport.addEventListener(
      'resize',
      this.directSurfaceViewportResizeListener
    );
  }

  private detachDirectSurfaceViewportListeners(): void {
    if (typeof window === 'undefined') {
      this.directSurfaceWindowResizeListener = null;
      this.directSurfaceViewportResizeListener = null;
      return;
    }
    if (this.directSurfaceWindowResizeListener) {
      window.removeEventListener('resize', this.directSurfaceWindowResizeListener);
      this.directSurfaceWindowResizeListener = null;
    }
    if (this.directSurfaceViewportResizeListener && window.visualViewport) {
      window.visualViewport.removeEventListener(
        'resize',
        this.directSurfaceViewportResizeListener
      );
      this.directSurfaceViewportResizeListener = null;
    }
  }

  private handleDirectSurfaceViewportResize(): void {
    this.measureDirectSurfaceHost(true);
    this.refreshDirectSurfaceSizing(true);
  }

  private scheduleDirectSurfaceViewportResize(): void {
    if (this.directSurfaceViewportSyncHandle !== undefined) {
      return;
    }
    if (typeof window !== 'undefined' && typeof window.requestAnimationFrame === 'function') {
      this.directSurfaceViewportSyncHandle = window.requestAnimationFrame(() => {
        this.directSurfaceViewportSyncHandle = undefined;
        this.handleDirectSurfaceViewportResize();
      });
      return;
    }
    this.directSurfaceViewportSyncHandle = window.setTimeout(() => {
      this.directSurfaceViewportSyncHandle = undefined;
      this.handleDirectSurfaceViewportResize();
    }, 16);
  }

  private cancelDirectSurfaceViewportSync(): void {
    if (this.directSurfaceViewportSyncHandle === undefined) {
      return;
    }
    if (typeof window !== 'undefined' && typeof window.cancelAnimationFrame === 'function') {
      window.cancelAnimationFrame(this.directSurfaceViewportSyncHandle);
    } else {
      window.clearTimeout(this.directSurfaceViewportSyncHandle);
    }
    this.directSurfaceViewportSyncHandle = undefined;
  }

  private refreshDirectSurfaceSizing(forceMeasure: boolean): void {
    if (!this.directSurfaceCanvas || !this.directSurfaceHost) {
      return;
    }
    this.measureDirectSurfaceHost(forceMeasure);
    const viewportChanged = this.directSurfaceViewportChanged;
    const hostWidth = Math.max(
      1,
      this.directSurfaceCssWidth || this.directSurfaceSourceWidth || 1
    );
    const hostHeight = Math.max(
      1,
      this.directSurfaceCssHeight || this.directSurfaceSourceHeight || 1
    );
    let targetWidth = Math.max(
      1,
      Math.round(hostWidth * this.directSurfaceDpr)
    );
    let targetHeight = Math.max(
      1,
      Math.round(hostHeight * this.directSurfaceDpr)
    );
    const maxPixels = this.getDirectSurfacePixelBudget();
    if (maxPixels > 0) {
      const fitted = fitSurfaceToPixelBudget(targetWidth, targetHeight, maxPixels);
      targetWidth = fitted.width;
      targetHeight = fitted.height;
    }
    const currentWidth = Math.max(
      1,
      this.directSurfaceBackingWidth || this.directSurfaceCanvas.width || 1
    );
    const currentHeight = Math.max(
      1,
      this.directSurfaceBackingHeight || this.directSurfaceCanvas.height || 1
    );
    const widthDelta = Math.abs(currentWidth - targetWidth);
    const heightDelta = Math.abs(currentHeight - targetHeight);
    if (widthDelta <= 1 && heightDelta <= 1) {
      this.directSurfaceViewportChanged = false;
      return;
    }
    const widthDriftRatio = widthDelta / Math.max(currentWidth, targetWidth);
    const heightDriftRatio = heightDelta / Math.max(currentHeight, targetHeight);
    // Avoid frequent tiny surface reallocations which can cause visible
    // sharpness pumping under fluctuating load.
    if (!viewportChanged && widthDriftRatio < 0.02 && heightDriftRatio < 0.02) {
      this.directSurfaceViewportChanged = false;
      return;
    }
    this.directSurfaceViewportChanged = false;
    this.applyDirectSurfaceSize(targetWidth, targetHeight);
    if (viewportChanged) {
      this.scheduleDirectSurfaceRecovery();
    }
  }

  private applyDirectSurfaceSize(width: number, height: number): void {
    if (!this.directSurfaceCanvas) {
      return;
    }
    if (
      this.directSurfaceBackingWidth === width &&
      this.directSurfaceBackingHeight === height
    ) {
      return;
    }
    this.directSurfaceBackingWidth = width;
    this.directSurfaceBackingHeight = height;
    if (this.directSurfaceUseWorker) {
      this.worker?.postMessage({
        type: 'resize_surface',
        width,
        height
      });
    } else {
      const snapshot = this.captureCanvasSnapshot(this.directSurfaceCanvas);
      this.directSurfaceCanvas.width = width;
      this.directSurfaceCanvas.height = height;
      const ctx =
        this.directSurfaceContext ??
        this.directSurfaceCanvas.getContext('2d', {
          alpha: false,
          desynchronized: true
        });
      if (ctx && isDirectCanvasContext(ctx)) {
        this.directSurfaceContext = ctx;
        this.restoreCanvasSnapshot(ctx, snapshot, width, height);
      }
    }
  }

  private captureCanvasSnapshot(
    source: HTMLCanvasElement
  ): OffscreenCanvas | HTMLCanvasElement | null {
    const width = Math.max(1, source.width || 0);
    const height = Math.max(1, source.height || 0);
    if (width <= 0 || height <= 0) {
      return null;
    }
    let snapshot: OffscreenCanvas | HTMLCanvasElement;
    if (typeof OffscreenCanvas !== 'undefined') {
      snapshot = new OffscreenCanvas(width, height);
    } else {
      const element = document.createElement('canvas');
      element.width = width;
      element.height = height;
      snapshot = element;
    }
    const ctx = getCanvasContext(snapshot);
    if (!ctx) {
      return null;
    }
    ctx.drawImage(source, 0, 0, width, height);
    return snapshot;
  }

  private restoreCanvasSnapshot(
    ctx: DirectCanvasContext,
    snapshot: OffscreenCanvas | HTMLCanvasElement | null,
    targetWidth: number,
    targetHeight: number
  ): void {
    if (!snapshot || targetWidth <= 0 || targetHeight <= 0) {
      return;
    }
    const sourceWidth = Math.max(1, snapshot.width || targetWidth);
    const sourceHeight = Math.max(1, snapshot.height || targetHeight);
    applySamplingPolicy(ctx, sourceWidth, sourceHeight, targetWidth, targetHeight);
    ctx.clearRect(0, 0, targetWidth, targetHeight);
    ctx.drawImage(snapshot, 0, 0, targetWidth, targetHeight);
  }

  private restoreCanvasSnapshotInto(
    canvas: HTMLCanvasElement,
    snapshot: OffscreenCanvas | HTMLCanvasElement | null
  ): void {
    if (!snapshot) {
      return;
    }
    const ctx = canvas.getContext('2d', {
      alpha: false,
      desynchronized: true
    });
    if (!ctx || !isDirectCanvasContext(ctx)) {
      return;
    }
    this.directSurfaceContext = ctx;
    this.restoreCanvasSnapshot(ctx, snapshot, canvas.width, canvas.height);
  }

  private measureDirectSurfaceHost(force: boolean): void {
    if (!this.directSurfaceHost) {
      return;
    }
    const now = Date.now();
    if (!force && now - this.directSurfaceLastMeasureMs < 250) {
      return;
    }
    this.directSurfaceLastMeasureMs = now;
    const previousCssWidth = this.directSurfaceCssWidth;
    const previousCssHeight = this.directSurfaceCssHeight;
    const previousNativeDpr = this.directSurfaceNativeDpr;
    const rect = this.directSurfaceHost.getBoundingClientRect();
    this.directSurfaceCssWidth = Math.max(
      1,
      Math.round(rect.width || this.directSurfaceSourceWidth || 1)
    );
    this.directSurfaceCssHeight = Math.max(
      1,
      Math.round(rect.height || this.directSurfaceSourceHeight || 1)
    );
    const nativeDpr =
      typeof window !== 'undefined' && Number.isFinite(window.devicePixelRatio)
        ? Math.max(window.devicePixelRatio, 1)
        : 1;
    this.directSurfaceNativeDpr = nativeDpr;
    if (
      previousCssWidth > 0 &&
      previousCssHeight > 0 &&
      (previousCssWidth !== this.directSurfaceCssWidth ||
        previousCssHeight !== this.directSurfaceCssHeight ||
        Math.abs(previousNativeDpr - nativeDpr) > 0.01)
    ) {
      this.directSurfaceViewportChanged = true;
    }
    const logicalSize = this.getDirectSurfaceLogicalSize();
    const sourcePixels = logicalSize.width * logicalSize.height;
    const profile = RENDER_PROFILE;
    const adaptive = this.getAdaptiveRenderState(this.directSurfaceActiveDisplay);
    let dprCap = profile.dprCapDefault;
    if (sourcePixels >= 2560 * 1440) {
      dprCap = Math.min(dprCap, profile.dprCapQhd);
    } else if (sourcePixels >= 1920 * 1080) {
      dprCap = Math.min(dprCap, profile.dprCapFullHd);
    }
    // Use smoothed stress signal instead of instant render timing to reduce
    // quality oscillation (blur-clear flicker) under borderline load.
    if (adaptive.stressEma >= 1.05) {
      dprCap = Math.min(dprCap, profile.dprCapHeavyLoad);
    } else if (adaptive.stressEma >= 0.65) {
      dprCap = Math.min(dprCap, profile.dprCapMediumLoad);
    }
    dprCap *= adaptive.dprScale;
    const sourceFitDpr =
      logicalSize.width > 0 &&
      logicalSize.height > 0 &&
      this.directSurfaceCssWidth > 0 &&
      this.directSurfaceCssHeight > 0
        ? Math.min(
            logicalSize.width / this.directSurfaceCssWidth,
            logicalSize.height / this.directSurfaceCssHeight
          )
        : 1;
    const dprFloor = adaptive.stressEma < 1.15
      ? Math.max(0.84, sourceFitDpr * 0.96)
      : 0.8;
    this.directSurfaceDpr = Math.min(nativeDpr, Math.max(dprFloor, dprCap));
  }

  private scheduleDirectSurfaceRecovery(): void {
    const activeDisplay = this.activeDisplay;
    if (
      activeDisplay === null ||
      !this.onNeedRefresh ||
      this.directSurfaceSourceWidth <= 0 ||
      this.directSurfaceSourceHeight <= 0
    ) {
      return;
    }
    const baselineFrameAt = this.lastFrameRenderedAt.get(activeDisplay) ?? 0;
    this.clearDirectSurfaceRecoveryTimers();
    this.directSurfaceRecoveryTimer = window.setTimeout(() => {
      this.directSurfaceRecoveryTimer = undefined;
      const currentDisplay = this.activeDisplay;
      if (currentDisplay === null) {
        return;
      }
      this.directSurfaceRecoveryDisplay = currentDisplay;
      this.directSurfaceRecoveryRequestedAt = Date.now();
      this.onNeedRefresh?.(currentDisplay);
      this.directSurfaceHardRecoveryTimer = window.setTimeout(() => {
        this.directSurfaceHardRecoveryTimer = undefined;
        const latestDisplay = this.activeDisplay;
        if (latestDisplay === null || latestDisplay !== currentDisplay) {
          this.directSurfaceRecoveryDisplay = null;
          return;
        }
        const latestFrameAt = this.lastFrameRenderedAt.get(currentDisplay) ?? 0;
        if (
          latestFrameAt > baselineFrameAt &&
          latestFrameAt >= this.directSurfaceRecoveryRequestedAt
        ) {
          this.directSurfaceRecoveryDisplay = null;
          this.directSurfaceRecoveryRequestedAt = 0;
          return;
        }
        this.resetDisplayState(currentDisplay);
        this.syncWorkerActiveDisplay(true);
        this.onNeedRefresh?.(currentDisplay);
        this.directSurfaceRecoveryDisplay = null;
        this.directSurfaceRecoveryRequestedAt = 0;
      }, 180);
    }, 60);
  }

  private clearDirectSurfaceRecoveryTimers(): void {
    if (this.directSurfaceRecoveryTimer !== undefined) {
      window.clearTimeout(this.directSurfaceRecoveryTimer);
      this.directSurfaceRecoveryTimer = undefined;
    }
    if (this.directSurfaceHardRecoveryTimer !== undefined) {
      window.clearTimeout(this.directSurfaceHardRecoveryTimer);
      this.directSurfaceHardRecoveryTimer = undefined;
    }
    this.directSurfaceRecoveryDisplay = null;
    this.directSurfaceRecoveryRequestedAt = 0;
  }

  private maybeCompleteDirectSurfaceRecovery(display: number): void {
    if (
      this.directSurfaceRecoveryDisplay !== display ||
      this.directSurfaceHardRecoveryTimer === undefined
    ) {
      return;
    }
    if (Date.now() < this.directSurfaceRecoveryRequestedAt) {
      return;
    }
    window.clearTimeout(this.directSurfaceHardRecoveryTimer);
    this.directSurfaceHardRecoveryTimer = undefined;
    this.directSurfaceRecoveryDisplay = null;
    this.directSurfaceRecoveryRequestedAt = 0;
  }

  private getDirectSurfaceLogicalSize(): DisplayGeometry {
    const display =
      this.activeDisplay !== null ? this.activeDisplay : this.directSurfaceActiveDisplay;
    const geometry = this.displayGeometries.get(display);
    if (geometry && geometry.width > 0 && geometry.height > 0) {
      return geometry;
    }
    return {
      width: Math.max(1, this.directSurfaceSourceWidth || 1),
      height: Math.max(1, this.directSurfaceSourceHeight || 1)
    };
  }

  private getDirectSurfacePixelBudget(): number {
    const sourcePixels = this.directSurfaceSourceWidth * this.directSurfaceSourceHeight;
    const profile = RENDER_PROFILE;
    const adaptive = this.getAdaptiveRenderState(this.directSurfaceActiveDisplay);
    let budget = profile.pixelBudgetDefault;
    if (sourcePixels >= 2560 * 1440) {
      budget = profile.pixelBudgetQhd;
    }
    budget = Math.max(budget, sourcePixels);
    budget = Math.max(640 * 360, Math.floor(budget * adaptive.budgetScale));
    const perf = this.displayPerf.get(this.directSurfaceActiveDisplay);
    if (!perf) {
      return budget;
    }
    const loadBaseBudget = Math.max(profile.pixelBudgetDefault, budget);
    const mediumLoadBudget = Math.max(
      960 * 540,
      Math.floor(loadBaseBudget * 0.84)
    );
    const heavyLoadBudget = Math.max(
      640 * 360,
      Math.floor(loadBaseBudget * 0.72)
    );
    if (
      perf.consecutiveSlowRenders >= 10 ||
      perf.avgRenderMs >= 31
    ) {
      return Math.min(budget, heavyLoadBudget);
    }
    if (adaptive.stressEma >= 1.28) {
      return Math.min(budget, heavyLoadBudget);
    }
    if (adaptive.stressEma >= 0.92) {
      return Math.min(budget, mediumLoadBudget);
    }
    return budget;
  }

  private decoderKey(display: number, codec: CodecType): string {
    return `${display}:${codec}`;
  }

  private isSoftwareBackedCodec(codec: CodecType): boolean {
    return codec === 'vp8' || codec === 'vp9' || codec === 'av1';
  }

  private sendDecodeToWorker(input: DecodeInput): boolean {
    if (this.isSoftwareBackedCodec(input.codec)) {
      return false;
    }
    if (
      !this.directSurfaceUseWorker ||
      !this.worker ||
      !this.workerReady ||
      !this.workerSurfaceAttached
    ) {
      return false;
    }
    const inputBytes = input.data.byteLength;
    const key = this.decoderKey(input.display, input.codec);
    if (!input.key && this.workerNeedsKeyFrame.has(key)) {
      this.requestRefresh(input.display, key);
      return true;
    }
    // An isolated keyframe can exceed the routine window without making
    // subsequent packets bypass the in-flight byte budget.
    const largeKeyframe = input.key && this.workerInFlightFrames === 0 &&
      inputBytes <= 24 * 1024 * 1024;
    if (!largeKeyframe && (
      this.workerInFlightFrames >= MAX_WORKER_IN_FLIGHT_FRAMES ||
      this.workerInFlightBytes + inputBytes > MAX_WORKER_IN_FLIGHT_BYTES
    )) {
      this.workerNeedsKeyFrame.add(key);
      this.markDisplayBackpressureDrop(input.display);
      this.requestRefresh(input.display, key);
      return true;
    }
    const payload = this.toTransferablePayload(input.data);
    this.workerInFlightFrames++;
    this.workerInFlightBytes += payload.byteLength;
    try {
      this.worker.postMessage(
        {
          type: 'decode',
          codec: input.codec,
          display: input.display,
          key: input.key,
          pts:
            typeof input.pts === 'string'
              ? Number(input.pts)
              : Number.isFinite(input.pts)
              ? Number(input.pts)
              : 0,
          data: payload
        },
        [payload.buffer]
      );
      if (input.key) {
        this.workerNeedsKeyFrame.delete(key);
      }
      return true;
    } catch (err) {
      this.workerInFlightFrames = Math.max(0, this.workerInFlightFrames - 1);
      this.workerInFlightBytes = Math.max(0, this.workerInFlightBytes - payload.byteLength);
      this.logger.error('Failed to post decode message to worker', err);
      return false;
    }
  }

  private toTransferablePayload(data: Uint8Array): Uint8Array {
    if (data.byteOffset === 0 && data.byteLength === data.buffer.byteLength) {
      return data;
    }
    return data.slice();
  }

  private ensureWorker(): void {
    if (
      !this.workerSupported ||
      this.workerUnavailable ||
      this.worker !== null
    ) {
      return;
    }
    this.workerFallbackTried = false;
    this.startWorker('module');
  }

  private startWorker(mode: WorkerMode): void {
    try {
      const worker =
        mode === 'module'
          ? new Worker(new URL('./video_worker.ts', import.meta.url), { type: 'module' })
          : new Worker(new URL('./video_worker.ts', import.meta.url));
      this.worker = worker;
      this.workerMode = mode;
      this.workerReady = false;
      this.workerSurfaceAttached = false;
      this.logger.info(`Starting video worker (${mode})`);
      this.armWorkerInitTimeout(mode);
      worker.onmessage = (event: MessageEvent<WorkerMessage>) => {
        if (this.worker === worker) {
          this.handleWorkerMessage(event.data);
        }
      };
      worker.onmessageerror = () => {
        this.logger.warn(`Video worker messageerror (${mode})`);
      };
      worker.onerror = (event: ErrorEvent) => {
        const detail =
          event.message ||
          `${event.filename || 'worker'}:${event.lineno || 0}:${event.colno || 0}`;
        this.logger.warn(`Video worker failed (${mode}): ${detail}`);
        if (this.worker !== worker) {
          return;
        }
        this.clearWorkerInitTimeout();
        if (mode === 'module' && !this.workerFallbackTried) {
          this.workerFallbackTried = true;
          this.shutdownWorker();
          this.startWorker('classic');
          return;
        }
        this.workerUnavailable = true;
        this.shutdownWorker();
      };
    } catch (err) {
      this.logger.warn(`Video worker startup threw (${mode})`, err);
      if (mode === 'module' && !this.workerFallbackTried) {
        this.workerFallbackTried = true;
        this.shutdownWorker();
        this.startWorker('classic');
        return;
      }
      this.workerUnavailable = true;
      this.shutdownWorker();
    }
  }

  private armWorkerInitTimeout(mode: WorkerMode): void {
    this.clearWorkerInitTimeout();
    this.workerInitTimer = window.setTimeout(() => {
      if (!this.worker || this.workerReady) {
        return;
      }
      this.logger.warn(`Video worker startup timed out (${mode})`);
      if (mode === 'module' && !this.workerFallbackTried) {
        this.workerFallbackTried = true;
        this.shutdownWorker();
        this.startWorker('classic');
        return;
      }
      this.workerUnavailable = true;
      this.shutdownWorker();
    }, 2500);
  }

  private clearWorkerInitTimeout(): void {
    if (this.workerInitTimer !== undefined) {
      window.clearTimeout(this.workerInitTimer);
      this.workerInitTimer = undefined;
    }
  }

  private tryAttachSurfaceToWorker(canvas: HTMLCanvasElement): boolean {
    if (!this.workerSupported || this.workerUnavailable) {
      return false;
    }
    // transferControlToOffscreen() must run before any 2D/WebGL context exists.
    if (this.directSurfaceContext) {
      return false;
    }
    this.ensureWorker();
    if (!this.worker || !this.workerReady || this.workerSurfaceAttached) {
      return this.workerSurfaceAttached;
    }
    if (typeof canvas.transferControlToOffscreen !== 'function') {
      return false;
    }
    try {
      const offscreen = canvas.transferControlToOffscreen();
      this.worker.postMessage(
        {
          type: 'attach_surface',
          canvas: offscreen,
          width: Math.max(1, canvas.width || 1),
          height: Math.max(1, canvas.height || 1)
        },
        [offscreen]
      );
      this.workerSurfaceAttached = true;
      this.directSurfaceUseWorker = true;
      this.directSurfaceContext = null;
      return true;
    } catch (err) {
      this.logger.warn('Failed to attach worker surface, fallback to main thread', err);
      this.workerUnavailable = true;
      this.shutdownWorker();
      return false;
    }
  }

  private tryUpgradeDirectSurfaceToWorker(): void {
    if (!this.worker || !this.workerReady || this.workerSurfaceAttached) {
      return;
    }
    if (!this.directSurfaceCanvas) {
      return;
    }
    let targetCanvas = this.directSurfaceCanvas;
    if (this.directSurfaceContext) {
      const replaced = this.replaceDirectSurfaceCanvas();
      if (!replaced) {
        return;
      }
      targetCanvas = replaced;
    }
    this.tryAttachSurfaceToWorker(targetCanvas);
  }

  private replaceDirectSurfaceCanvas(): HTMLCanvasElement | null {
    if (!this.directSurfaceHost || !this.directSurfaceCanvas) {
      return null;
    }
    const previous = this.directSurfaceCanvas;
    const snapshot = this.captureCanvasSnapshot(previous);
    const canvas = this.createDirectSurfaceCanvasElement();
    canvas.width = Math.max(
      1,
      this.directSurfaceBackingWidth || previous.width || 1
    );
    canvas.height = Math.max(
      1,
      this.directSurfaceBackingHeight || previous.height || 1
    );
    try {
      if (previous.parentElement === this.directSurfaceHost) {
        this.directSurfaceHost.replaceChild(canvas, previous);
      } else {
        this.directSurfaceHost.textContent = '';
        this.directSurfaceHost.append(canvas);
      }
    } catch (err) {
      this.logger.warn('Failed to replace direct surface canvas for worker attach', err);
      return null;
    }
    this.directSurfaceCanvas = canvas;
    this.directSurfaceContext = null;
    this.restoreCanvasSnapshotInto(canvas, snapshot);
    this.directSurfaceLastMeasureMs = 0;
    this.refreshDirectSurfaceSizing(true);
    return canvas;
  }

  private restoreDirectSurfaceCanvasFromWorker(): void {
    const replaced = this.replaceDirectSurfaceCanvas();
    if (!replaced) {
      this.directSurfaceContext = null;
      return;
    }
    this.directSurfaceCanvas = replaced;
    this.directSurfaceContext = null;
  }

  private detachSurfaceFromWorker(restoreCanvas = false): void {
    const usedWorkerSurface = this.directSurfaceUseWorker || this.workerSurfaceAttached;
    if (this.worker && this.workerSurfaceAttached) {
      this.worker.postMessage({ type: 'detach_surface' });
    }
    this.workerSurfaceAttached = false;
    this.directSurfaceUseWorker = false;
    if (restoreCanvas && usedWorkerSurface) {
      this.restoreDirectSurfaceCanvasFromWorker();
    }
  }

  private handleWorkerMessage(message: WorkerMessage): void {
    if (!message || typeof message !== 'object') {
      return;
    }
    if (message.type === 'ready') {
      this.clearWorkerInitTimeout();
      if (!message.canDecode) {
        this.logger.warn(
          `Video worker unavailable in this browser context${
            message.reason ? `: ${message.reason}` : ''
          } (${this.workerMode ?? 'unknown'})`
        );
        this.workerUnavailable = true;
        this.shutdownWorker();
        return;
      }
      this.workerReady = true;
      this.workerDecodeFailureWindowStart = 0;
      this.workerDecodeFailureCount = 0;
      this.logger.info(`Video worker ready (${this.workerMode ?? 'unknown'})`);
      this.syncWorkerActiveDisplay(false);
      this.tryUpgradeDirectSurfaceToWorker();
      return;
    }
    if (message.type === 'frame') {
      if (!this.isActiveDisplay(message.display)) {
        return;
      }
      this.directSurfaceSourceWidth = Math.max(1, Math.floor(message.width || 0));
      this.directSurfaceSourceHeight = Math.max(1, Math.floor(message.height || 0));
      this.mergeWorkerFramePerf(message);
      this.refreshDirectSurfaceSizing(true);
      this.notifyFrame(
        message.display, message.width, message.height, message.submittedFrames, message.submitWindowMs
      );
      return;
    }
    if (message.type === 'need_refresh') {
      if (this.onNeedRefresh && this.isActiveDisplay(message.display)) {
        const display = Number(message.display);
        const normDisplay =
          Number.isFinite(display) && display >= 0 ? Math.floor(display) : 0;
        if (message.overloaded) this.decoderOverloaded.add(normDisplay);
        this.requestRefresh(normDisplay, `worker:${normDisplay}`);
      }
      return;
    }
    if (message.type === 'ack') {
      this.workerInFlightFrames = Math.max(0, this.workerInFlightFrames - 1);
      this.workerInFlightBytes = Math.max(
        0,
        this.workerInFlightBytes - (message.bytes || 0)
      );
      return;
    }
    if (message.type === 'log') {
      if (
        message.message.startsWith('Worker decode failed') ||
        message.message.startsWith('Worker decoder error')
      ) {
        this.trackWorkerDecodeFailure();
      }
      if (message.level === 'error') {
        this.logger.error(message.message);
      } else {
        this.logger.warn(message.message);
      }
    }
  }

  private shutdownWorker(): void {
    this.clearWorkerInitTimeout();
    this.detachSurfaceFromWorker(true);
    if (this.worker) {
      try {
        this.worker.postMessage({ type: 'close' });
      } catch {
        // ignore
      }
      this.worker.terminate();
    }
    this.worker = null;
    this.workerMode = null;
    this.workerReady = false;
    this.workerSurfaceAttached = false;
    this.directSurfaceUseWorker = false;
    this.workerInFlightFrames = 0;
    this.workerInFlightBytes = 0;
    this.workerNeedsKeyFrame.clear();
    this.workerDecodeFailureWindowStart = 0;
    this.workerDecodeFailureCount = 0;
  }

  private clearDisplayCodecState(display: number, keepCodec?: CodecType): void {
    const keepKey = keepCodec ? this.decoderKey(display, keepCodec) : '';
    const prefix = `${display}:`;
    for (const [key, decoder] of this.decoders.entries()) {
      if (!key.startsWith(prefix) || key === keepKey) {
        continue;
      }
      try {
        decoder.close();
      } catch {
        // ignore
      }
      this.decoders.delete(key);
      this.decoderBooting.delete(key);
      this.pendingDecodeInputs.delete(key);
      this.decoderNeedsKeyFrame.delete(key);
      this.decoderLastPts.delete(key);
      this.needRefreshLastSentAt.delete(key);
    }
    for (const [key, decoder] of this.softwareDecoders.entries()) {
      if (!key.startsWith(prefix) || key === keepKey) {
        continue;
      }
      void decoder.then((item) => item.close());
      this.softwareDecoders.delete(key);
      this.decoderNeedsKeyFrame.delete(key);
      this.decoderLastPts.delete(key);
      this.needRefreshLastSentAt.delete(key);
    }
    for (const key of [...this.decoderBooting.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.decoderBooting.delete(key);
      }
    }
    for (const key of [...this.pendingDecodeInputs.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.pendingDecodeInputs.delete(key);
      }
    }
    for (const key of [...this.pendingDecodeBytes.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.pendingDecodeBytes.delete(key);
      }
    }
    for (const key of [...this.pendingSoftwareInputs.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.pendingSoftwareInputs.delete(key);
      }
    }
    for (const key of [...this.pendingSoftwareBytes.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.pendingSoftwareBytes.delete(key);
      }
    }
    for (const key of [...this.softwarePumps.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.softwarePumps.delete(key);
      }
    }
    for (const key of [...this.decoderNeedsKeyFrame.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.decoderNeedsKeyFrame.delete(key);
      }
    }
    for (const key of [...this.decoderLastPts.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.decoderLastPts.delete(key);
      }
    }
    for (const key of [...this.needRefreshLastSentAt.keys()]) {
      if (key.startsWith(prefix) && key !== keepKey) {
        this.needRefreshLastSentAt.delete(key);
      }
    }
  }

  private enqueuePendingDecodeInput(key: string, input: DecodeInput): void {
    let queue = this.pendingDecodeInputs.get(key);
    if (!queue) {
      queue = [];
      this.pendingDecodeInputs.set(key, queue);
    }
    let bytes = this.pendingDecodeBytes.get(key) ?? 0;
    const inputBytes = input.data.byteLength;

    if (input.key) {
      queue.length = 0;
      bytes = 0;
      queue.push(input);
      bytes += inputBytes;
      this.pendingDecodeBytes.set(key, bytes);
      return;
    }

    if (
      queue.length >= MAX_PENDING_WEBCODECS_FRAMES ||
      bytes + inputBytes > MAX_PENDING_WEBCODECS_BYTES
    ) {
      if (queue.length > 0 && queue[0].key) {
        this.markDisplayBackpressureDrop(input.display);
        this.requestRefresh(input.display, key);
        return;
      }
      while (
        queue.length >= MAX_PENDING_WEBCODECS_FRAMES ||
        bytes + inputBytes > MAX_PENDING_WEBCODECS_BYTES
      ) {
        const dropped = queue.shift();
        if (dropped) {
          bytes = Math.max(0, bytes - dropped.data.byteLength);
        } else {
          break;
        }
      }
    }
    queue.push(input);
    bytes += inputBytes;
    this.pendingDecodeBytes.set(key, bytes);
  }

  private decodeWithDecoder(decoder: VideoDecoder, input: DecodeInput): void {
    const key = this.decoderKey(input.display, input.codec);
    if (this.shouldWaitForKeyframe(key, input.display, input.key)) {
      return;
    }
    if (this.shouldDropForBackpressure(decoder, input, key)) {
      this.markDisplayBackpressureDrop(input.display);
      return;
    }
    const timestamp = this.normalizeTimestamp(key, input.pts);
    const chunk = new EncodedVideoChunk({
      type: input.key ? 'key' : 'delta',
      timestamp,
      data: input.data
    });
    try {
      decoder.decode(chunk);
    } catch (err) {
      this.decoderNeedsKeyFrame.set(key, true);
      this.needRefreshLastSentAt.delete(key);
      this.requestRefresh(input.display, key);
      this.logDecodeError(err);
    }
  }

  private shouldWaitForKeyframe(
    decoderKey: string,
    display: number,
    isKeyFrame: boolean
  ): boolean {
    const needsKey = this.decoderNeedsKeyFrame.get(decoderKey) !== false;
    if (!needsKey) {
      return false;
    }
    if (!isKeyFrame) {
      this.requestRefresh(display, decoderKey);
      return true;
    }
    this.decoderNeedsKeyFrame.set(decoderKey, false);
    this.needRefreshLastSentAt.delete(decoderKey);
    return false;
  }

  private normalizeTimestamp(decoderKey: string, pts?: number | string): number {
    const raw =
      typeof pts === 'string' ? Number(pts) : Number.isFinite(pts) ? Number(pts) : 0;
    const last = this.decoderLastPts.get(decoderKey);
    let next = Number.isFinite(raw) ? Math.floor(raw) : 0;
    if (!Number.isFinite(next) || next < 0) {
      next = last !== undefined ? last + 1 : 0;
    }
    if (last !== undefined && next <= last) {
      next = last + 1;
    }
    this.decoderLastPts.set(decoderKey, next);
    return next;
  }

  private shouldDropForBackpressure(
    decoder: VideoDecoder,
    input: DecodeInput,
    decoderKey: string
  ): boolean {
    if (input.key) {
      return false;
    }
    const queueSize = decoder.decodeQueueSize;
    const dropThreshold = 16;
    if (queueSize <= dropThreshold) {
      return false;
    }
    const now = Date.now();
    this.decoderNeedsKeyFrame.set(decoderKey, true);
    this.needRefreshLastSentAt.delete(decoderKey);
    this.requestRefresh(input.display, decoderKey);
    if (now - this.lastQueueOverflowLogMs > 1500) {
      this.lastQueueOverflowLogMs = now;
      this.logger.warn(
        `Decoder queue overflow (${queueSize}>${dropThreshold}), waiting keyframe for display ${input.display}`
      );
    }
    return true;
  }

  private getDisplayPerf(display: number): DisplayPerf {
    const existing = this.displayPerf.get(display);
    if (existing) {
      return existing;
    }
    const created: DisplayPerf = {
      avgRenderMs: 0,
      consecutiveSlowRenders: 0,
      droppedBackpressure: 0,
      droppedStale: 0
    };
    this.displayPerf.set(display, created);
    return created;
  }

  private markDisplayBackpressureDrop(display: number): void {
    this.decoderOverloaded.add(display);
    const perf = this.getDisplayPerf(display);
    perf.droppedBackpressure += 1;
    this.maybeAdjustAdaptiveRenderScale(display);
  }

  private markDisplayStaleDrop(display: number): void {
    const perf = this.getDisplayPerf(display);
    perf.droppedStale += 1;
    this.maybeAdjustAdaptiveRenderScale(display);
  }

  private recordRenderCost(display: number, renderMs: number): void {
    const perf = this.getDisplayPerf(display);
    if (!Number.isFinite(renderMs) || renderMs < 0) {
      return;
    }
    if (perf.avgRenderMs === 0) {
      perf.avgRenderMs = renderMs;
    } else {
      perf.avgRenderMs = perf.avgRenderMs * 0.85 + renderMs * 0.15;
    }
    if (renderMs > 24) {
      perf.consecutiveSlowRenders = Math.min(10, perf.consecutiveSlowRenders + 1);
    } else if (perf.consecutiveSlowRenders > 0) {
      perf.consecutiveSlowRenders -= 1;
    }
    this.maybeAdjustAdaptiveRenderScale(display);
  }

  private mergeWorkerFramePerf(message: WorkerFrameMessage): void {
    const perf = this.getDisplayPerf(message.display);
    const avgRenderMs = Number(message.avgRenderMs);
    if (Number.isFinite(avgRenderMs) && avgRenderMs >= 0) {
      perf.avgRenderMs =
        perf.avgRenderMs === 0 ? avgRenderMs : perf.avgRenderMs * 0.5 + avgRenderMs * 0.5;
    }
    const consecutiveSlowRenders = Number(message.consecutiveSlowRenders);
    if (
      Number.isFinite(consecutiveSlowRenders) &&
      consecutiveSlowRenders >= 0
    ) {
      perf.consecutiveSlowRenders = Math.floor(consecutiveSlowRenders);
    }
    const droppedBackpressure = Number(message.droppedBackpressure);
    if (Number.isFinite(droppedBackpressure) && droppedBackpressure >= 0) {
      if (droppedBackpressure > perf.droppedBackpressure) {
        this.decoderOverloaded.add(message.display);
        perf.droppedBackpressure = Math.floor(droppedBackpressure);
      }
    }
    const droppedStale = Number(message.droppedStale);
    if (Number.isFinite(droppedStale) && droppedStale >= 0) {
      perf.droppedStale = Math.max(perf.droppedStale, Math.floor(droppedStale));
    }
    this.maybeAdjustAdaptiveRenderScale(message.display);
  }

  private getAdaptiveRenderState(display: number): AdaptiveRenderState {
    const existing = this.adaptiveRenderState.get(display);
    if (existing) {
      return existing;
    }
    const perf = this.displayPerf.get(display);
    const created: AdaptiveRenderState = {
      budgetScale: 1,
      dprScale: 1,
      lastAdjustMs: 0,
      lastEvalMs: 0,
      lastBackpressureDrops: perf?.droppedBackpressure ?? 0,
      lastStaleDrops: perf?.droppedStale ?? 0,
      stressEma: 0,
      badWindows: 0,
      goodWindows: 0,
      pendingDownscaleConfirmations: 0
    };
    this.adaptiveRenderState.set(display, created);
    return created;
  }

  private maybeAdjustAdaptiveRenderScale(display: number): void {
    const perf = this.displayPerf.get(display);
    if (!perf) {
      return;
    }
    const state = this.getAdaptiveRenderState(display);
    const now = Date.now();
    const startupUntil = this.adaptiveStartupUntil.get(display) ?? 0;
    if (startupUntil > now) {
      state.lastEvalMs = now;
      state.lastBackpressureDrops = perf.droppedBackpressure;
      state.lastStaleDrops = perf.droppedStale;
      state.badWindows = 0;
      state.goodWindows = 0;
      state.pendingDownscaleConfirmations = 0;
      return;
    }
    if (
      state.lastEvalMs > 0 &&
      now - state.lastEvalMs < ADAPTIVE_EVAL_MIN_INTERVAL_MS
    ) {
      return;
    }
    const evalElapsedMs =
      state.lastEvalMs > 0 ? now - state.lastEvalMs : 1000;
    state.lastEvalMs = now;
    const dtSec = Math.max(evalElapsedMs / 1000, 0.2);
    const newBackpressureDrops = Math.max(
      0,
      perf.droppedBackpressure - state.lastBackpressureDrops
    );
    const newStaleDrops = Math.max(0, perf.droppedStale - state.lastStaleDrops);
    const stalePerSec = newStaleDrops / dtSec;

    const avgHeavyMs = 29;
    const avgMediumMs = 24;
    const avgLightMs = 20;
    const avgGoodMs = 11;
    const slowHardThreshold = 8;
    const slowMediumThreshold = 4;
    const slowLightThreshold = 2;
    const dropWeight = 0.3;
    const staleWeight = 0.038;
    const hardBadBackpressure = 3;
    const hardBadAvgMs = 27;
    const stressBadThreshold = 1.05;
    const stressGoodThreshold = 0.28;
    const staleGoodThreshold = 1.05;
    const badWindowsTrigger = 3;
    const goodWindowsTrigger = 7;
    const budgetDownHard = 0.09;
    const budgetDownSoft = 0.07;
    const dprDownHard = 0.08;
    const dprDownSoft = 0.06;
    const budgetUp = 0.04;
    const dprUp = 0.03;
    const budgetRecovery = 0.025;
    const dprRecovery = 0.018;

    let stressScore = 0;
    if (perf.avgRenderMs >= avgHeavyMs) {
      stressScore += 0.95;
    } else if (perf.avgRenderMs >= avgMediumMs) {
      stressScore += 0.6;
    } else if (perf.avgRenderMs >= avgLightMs) {
      stressScore += 0.35;
    } else if (perf.avgRenderMs > 0 && perf.avgRenderMs <= avgGoodMs) {
      stressScore -= 0.08;
    }
    if (perf.consecutiveSlowRenders >= slowHardThreshold) {
      stressScore += 0.65;
    } else if (perf.consecutiveSlowRenders >= slowMediumThreshold) {
      stressScore += 0.32;
    } else if (perf.consecutiveSlowRenders >= slowLightThreshold) {
      stressScore += 0.12;
    }
    stressScore += Math.min(
      0.95,
      newBackpressureDrops * dropWeight + stalePerSec * staleWeight
    );
    const emaKeep = 0.84;
    const emaNew = 1 - emaKeep;
    state.stressEma =
      state.stressEma === 0 ? stressScore : state.stressEma * emaKeep + stressScore * emaNew;

    const hardBad =
      newBackpressureDrops >= hardBadBackpressure ||
      perf.consecutiveSlowRenders >= slowHardThreshold ||
      perf.avgRenderMs >= hardBadAvgMs;
    const bad = hardBad || state.stressEma >= stressBadThreshold;
    const good =
      !hardBad &&
      state.stressEma <= stressGoodThreshold &&
      perf.avgRenderMs > 0 &&
      perf.avgRenderMs <= avgGoodMs &&
      newBackpressureDrops === 0 &&
      stalePerSec < staleGoodThreshold;

    if (bad) {
      state.badWindows = Math.min(8, state.badWindows + 1);
      state.goodWindows = 0;
    } else if (good) {
      state.goodWindows = Math.min(12, state.goodWindows + 1);
      state.badWindows = 0;
      state.pendingDownscaleConfirmations = 0;
    } else {
      if (state.badWindows > 0) {
        state.badWindows -= 1;
      }
      if (state.goodWindows > 0) {
        state.goodWindows -= 1;
      }
      if (!bad && state.pendingDownscaleConfirmations > 0) {
        state.pendingDownscaleConfirmations -= 1;
      }
    }

    const bounds = ADAPTIVE_RENDER_SCALE_BOUNDS;
    const canDecrease = now - state.lastAdjustMs >= ADAPTIVE_DECREASE_COOLDOWN_MS;
    const canIncrease = now - state.lastAdjustMs >= ADAPTIVE_INCREASE_COOLDOWN_MS;
    const prevBudgetScale = state.budgetScale;
    const prevDprScale = state.dprScale;

    let nextBudgetScale = state.budgetScale;
    let nextDprScale = state.dprScale;
    if (state.badWindows >= badWindowsTrigger && canDecrease) {
      state.pendingDownscaleConfirmations = Math.min(
        ADAPTIVE_DECREASE_CONFIRMATION_COUNT,
        state.pendingDownscaleConfirmations + 1
      );
      if (state.pendingDownscaleConfirmations >= ADAPTIVE_DECREASE_CONFIRMATION_COUNT) {
        const budgetDelta = bad ? budgetDownHard : budgetDownSoft;
        const dprDelta = bad ? dprDownHard : dprDownSoft;
        nextBudgetScale -= budgetDelta;
        nextDprScale -= dprDelta;
        state.badWindows = 0;
        state.pendingDownscaleConfirmations = 0;
        state.lastAdjustMs = now;
      } else {
        state.lastAdjustMs = now;
      }
    } else if (state.goodWindows >= goodWindowsTrigger && canIncrease) {
      nextBudgetScale += budgetUp;
      nextDprScale += dprUp;
      state.goodWindows = 0;
      state.pendingDownscaleConfirmations = 0;
      state.lastAdjustMs = now;
    } else if (
      !bad &&
      now - state.lastAdjustMs >= ADAPTIVE_RECOVERY_COOLDOWN_MS &&
      (state.budgetScale < 1 || state.dprScale < 1)
    ) {
      nextBudgetScale += budgetRecovery;
      nextDprScale += dprRecovery;
      state.pendingDownscaleConfirmations = 0;
      state.lastAdjustMs = now;
    }

    nextBudgetScale = clamp(nextBudgetScale, bounds.minBudgetScale, bounds.maxBudgetScale);
    nextDprScale = clamp(nextDprScale, bounds.minDprScale, bounds.maxDprScale);
    if (Math.abs(nextBudgetScale - 1) < 0.02) {
      nextBudgetScale = 1;
    }
    if (Math.abs(nextDprScale - 1) < 0.02) {
      nextDprScale = 1;
    }
    state.budgetScale = nextBudgetScale;
    state.dprScale = nextDprScale;
    state.lastBackpressureDrops = perf.droppedBackpressure;
    state.lastStaleDrops = perf.droppedStale;

    if (
      display === this.directSurfaceActiveDisplay &&
      (Math.abs(state.budgetScale - prevBudgetScale) >= 0.05 ||
        Math.abs(state.dprScale - prevDprScale) >= 0.05)
    ) {
      this.measureDirectSurfaceHost(true);
      this.refreshDirectSurfaceSizing(true);
    }
  }

  private normalizeDisplay(display: number | null | undefined): number | null {
    const normalized = Math.floor(Number(display));
    if (!Number.isFinite(normalized) || normalized < 0) {
      return null;
    }
    return normalized;
  }

  private isActiveDisplay(display: number): boolean {
    const normalized = this.normalizeDisplay(display);
    return this.activeDisplay === null || normalized === this.activeDisplay;
  }

  private clearPendingFrame(display: number): void {
    const pending = this.pendingFrames.get(display);
    if (pending) {
      pending.close();
      this.pendingFrames.delete(display);
    }
    this.renderScheduled.delete(display);
  }

  private resetDisplayState(display: number): void {
    for (const key of this.workerNeedsKeyFrame) {
      if (key.startsWith(`${display}:`)) this.workerNeedsKeyFrame.delete(key);
    }
    this.clearPendingFrame(display);
    this.clearDisplayCodecState(display);
    this.displayPerf.delete(display);
    this.adaptiveRenderState.delete(display);
    this.adaptiveStartupUntil.delete(display);
    this.lastFrameRenderedAt.delete(display);
    this.notifiedFrameSize.delete(display);
    this.canvases.delete(display);
    this.contexts.delete(display);
    this.softwareSourceCanvases.delete(display);
  }

  private clearInactiveDisplayState(activeDisplay: number | null): void {
    if (activeDisplay === null) {
      return;
    }
    for (const display of [...this.pendingFrames.keys()]) {
      if (display !== activeDisplay) {
        this.clearPendingFrame(display);
      }
    }
    for (const display of [...this.displayPerf.keys()]) {
      if (display !== activeDisplay) {
        this.displayPerf.delete(display);
      }
    }
    for (const display of [...this.adaptiveRenderState.keys()]) {
      if (display !== activeDisplay) {
        this.adaptiveRenderState.delete(display);
      }
    }
    for (const display of [...this.adaptiveStartupUntil.keys()]) {
      if (display !== activeDisplay) {
        this.adaptiveStartupUntil.delete(display);
      }
    }
    for (const display of [...this.lastFrameRenderedAt.keys()]) {
      if (display !== activeDisplay) {
        this.lastFrameRenderedAt.delete(display);
      }
    }
    for (const display of [...this.notifiedFrameSize.keys()]) {
      if (display !== activeDisplay) {
        this.notifiedFrameSize.delete(display);
      }
    }
    for (const display of [...this.canvases.keys()]) {
      if (display !== activeDisplay) {
        this.canvases.delete(display);
      }
    }
    for (const display of [...this.contexts.keys()]) {
      if (display !== activeDisplay) {
        this.contexts.delete(display);
      }
    }
    for (const display of [...this.softwareSourceCanvases.keys()]) {
      if (display !== activeDisplay) {
        this.softwareSourceCanvases.delete(display);
      }
    }
    this.clearInactiveCodecState(activeDisplay);
  }

  private clearInactiveCodecState(activeDisplay: number): void {
    const prefix = `${activeDisplay}:`;
    for (const [key, decoder] of this.decoders.entries()) {
      if (key.startsWith(prefix)) {
        continue;
      }
      try {
        decoder.close();
      } catch {
        // ignore
      }
      this.decoders.delete(key);
      this.decoderBooting.delete(key);
      this.pendingDecodeInputs.delete(key);
      this.decoderNeedsKeyFrame.delete(key);
      this.decoderLastPts.delete(key);
      this.needRefreshLastSentAt.delete(key);
    }
    for (const [key, decoder] of this.softwareDecoders.entries()) {
      if (key.startsWith(prefix)) {
        continue;
      }
      void decoder.then((item) => item.close());
      this.softwareDecoders.delete(key);
      this.decoderNeedsKeyFrame.delete(key);
      this.decoderLastPts.delete(key);
      this.needRefreshLastSentAt.delete(key);
    }
    for (const key of [...this.decoderBooting.keys()]) {
      if (!key.startsWith(prefix)) {
        this.decoderBooting.delete(key);
      }
    }
    for (const key of [...this.pendingDecodeInputs.keys()]) {
      if (!key.startsWith(prefix)) {
        this.pendingDecodeInputs.delete(key);
      }
    }
    for (const key of [...this.pendingDecodeBytes.keys()]) {
      if (!key.startsWith(prefix)) {
        this.pendingDecodeBytes.delete(key);
      }
    }
    for (const key of [...this.pendingSoftwareInputs.keys()]) {
      if (!key.startsWith(prefix)) {
        this.pendingSoftwareInputs.delete(key);
      }
    }
    for (const key of [...this.pendingSoftwareBytes.keys()]) {
      if (!key.startsWith(prefix)) {
        this.pendingSoftwareBytes.delete(key);
      }
    }
    for (const key of [...this.softwarePumps.keys()]) {
      if (!key.startsWith(prefix)) {
        this.softwarePumps.delete(key);
      }
    }
    for (const key of [...this.decoderNeedsKeyFrame.keys()]) {
      if (!key.startsWith(prefix)) {
        this.decoderNeedsKeyFrame.delete(key);
      }
    }
    for (const key of [...this.decoderLastPts.keys()]) {
      if (!key.startsWith(prefix)) {
        this.decoderLastPts.delete(key);
      }
    }
    for (const key of [...this.needRefreshLastSentAt.keys()]) {
      if (!key.startsWith(prefix)) {
        this.needRefreshLastSentAt.delete(key);
      }
    }
  }

  private requestRefresh(display: number, decoderKey: string): void {
    if (!this.onNeedRefresh || !this.isActiveDisplay(display)) {
      return;
    }
    const now = Date.now();
    const last = this.needRefreshLastSentAt.get(decoderKey) ?? 0;
    if (now - last < 900) {
      return;
    }
    this.needRefreshLastSentAt.set(decoderKey, now);
    this.onNeedRefresh(display);
  }

  private syncWorkerActiveDisplay(reset = false): void {
    if (!this.worker || !this.workerReady || this.activeDisplay === null) {
      return;
    }
    const message: WorkerSetActiveDisplayMessage = {
      type: 'set_active_display',
      display: this.activeDisplay,
      reset
    };
    this.worker.postMessage(message);
  }

  private logDecodeError(err: unknown): void {
    const now = Date.now();
    if (now - this.lastDecodeErrorLogMs > 3000) {
      const suppressed = this.suppressedDecodeErrorCount;
      this.suppressedDecodeErrorCount = 0;
      this.lastDecodeErrorLogMs = now;
      if (suppressed > 0) {
        this.logger.error(`Video decode failed (${suppressed} suppressed)`, err);
      } else {
        this.logger.error('Video decode failed', err);
      }
      return;
    }
    this.suppressedDecodeErrorCount += 1;
  }

  private logDecoderError(err: unknown): void {
    const now = Date.now();
    if (now - this.lastDecoderErrorLogMs > 3000) {
      const suppressed = this.suppressedDecoderErrorCount;
      this.suppressedDecoderErrorCount = 0;
      this.lastDecoderErrorLogMs = now;
      if (suppressed > 0) {
        this.logger.error(`VideoDecoder error (${suppressed} suppressed)`, err);
      } else {
        this.logger.error('VideoDecoder error', err);
      }
      return;
    }
    this.suppressedDecoderErrorCount += 1;
  }

  private trackWorkerDecodeFailure(): void {
    if (!this.worker || !this.directSurfaceUseWorker) {
      return;
    }
    const now = Date.now();
    if (now - this.workerDecodeFailureWindowStart > 2000) {
      this.workerDecodeFailureWindowStart = now;
      this.workerDecodeFailureCount = 1;
      return;
    }
    this.workerDecodeFailureCount += 1;
    if (this.workerDecodeFailureCount < 24) {
      return;
    }
    this.logger.warn('Video worker decode unstable, fallback to main-thread decoding');
    this.workerUnavailable = true;
    this.shutdownWorker();
    if (this.activeDisplay !== null) {
      this.resetDisplayState(this.activeDisplay);
      this.onNeedRefresh?.(this.activeDisplay);
    }
  }
}

export class SoftwareDecoder {
  private readonly display: number;
  private readonly module: OgvDecoderModule;
  private readonly logger: Logger;
  private readonly onFrame: (
    display: number,
    rgba: Uint8Array,
    width: number,
    height: number,
    displayWidth: number,
    displayHeight: number
  ) => void;
  private readonly ready: Promise<void>;
  private queue = Promise.resolve(true);
  private closed = false;
  private queueFrames = 0;
  private queueBytes = 0;

  constructor(
    display: number,
    module: OgvDecoderModule,
    logger: Logger,
    onFrame: (
      display: number,
      rgba: Uint8Array,
      width: number,
      height: number,
      displayWidth: number,
      displayHeight: number
    ) => void
  ) {
    this.display = display;
    this.module = module;
    this.logger = logger;
    this.onFrame = onFrame;
    this.ready = new Promise((resolve) => {
      this.module.init(() => resolve());
    });
  }

  isClosed(): boolean {
    return this.closed;
  }

  getQueueFrames(): number {
    return this.queueFrames;
  }

  getQueueBytes(): number {
    return this.queueBytes;
  }

  close(): void {
    this.closed = true;
    this.queueFrames = 0;
    this.queueBytes = 0;
    try {
      this.module.close();
    } catch {
      // ignore
    }
  }

  async decode(input: DecodeInput): Promise<boolean> {
    if (this.closed) {
      return false;
    }
    await this.ready;
    if (this.closed) {
      return false;
    }
    const byteLength = input.data.byteLength;
    if (
      this.queueFrames >= MAX_SOFTWARE_DECODER_QUEUE_FRAMES ||
      this.queueBytes + byteLength > MAX_SOFTWARE_DECODER_QUEUE_BYTES
    ) {
      if (!input.key) {
        return false;
      }
    }
    this.queueFrames++;
    this.queueBytes += byteLength;
    this.queue = this.queue.catch(() => false).then(async () => {
      try {
        if (this.closed) {
          return false;
        }
        return await this.decodeFrame(input);
      } finally {
        this.queueFrames = Math.max(0, this.queueFrames - 1);
        this.queueBytes = Math.max(0, this.queueBytes - byteLength);
      }
    });
    return this.queue;
  }

  private async decodeFrame(input: DecodeInput): Promise<boolean> {
    if (this.closed) {
      return false;
    }
    const ok = await new Promise<boolean>((resolve) => {
      try {
        this.module.processFrame(copyToArrayBuffer(input.data), (success) =>
          resolve(success)
        );
      } catch {
        resolve(false);
      }
    });
    if (this.closed) {
      return false;
    }
    if (!ok) {
      if (input.key) {
        this.logger.warn(`Software ${input.codec} decoder rejected a key frame`);
      }
      return false;
    }
    const frame = this.module.frameBuffer;
    if (!frame) {
      return false;
    }
    try {
      const format = frame.format;
      const rgba = yuvToRgba(frame);
      const width = format.cropWidth || format.width;
      const height = format.cropHeight || format.height;
      const displayWidth = format.displayWidth || width;
      const displayHeight = format.displayHeight || height;
      this.onFrame(
        this.display,
        rgba,
        width,
        height,
        displayWidth,
        displayHeight
      );
      return true;
    } catch (err) {
      this.logger.error('Software video decode failed', err);
      return false;
    } finally {
      this.module.recycleFrame?.(frame);
    }
  }
}

function nowMs(): number {
  if (typeof performance !== 'undefined' && typeof performance.now === 'function') {
    return performance.now();
  }
  return Date.now();
}

function canUseVideoWorker(): boolean {
  if (
    typeof Worker === 'undefined' ||
    typeof OffscreenCanvas === 'undefined' ||
    typeof HTMLCanvasElement === 'undefined'
  ) {
    return false;
  }
  if (typeof VideoDecoder === 'undefined') {
    return false;
  }
  return typeof HTMLCanvasElement.prototype.transferControlToOffscreen === 'function';
}

export async function detectDecodingSupport(): Promise<DecodingSupport> {
  const [vp8Web, vp9Web, av1Web, h264Web, h265Web] = await Promise.all([
    detectCodecSupport(CODEC_CONFIG.vp8),
    detectCodecSupport(CODEC_CONFIG.vp9),
    detectCodecSupport(CODEC_CONFIG.av1),
    detectCodecSupport(CODEC_CONFIG.h264),
    detectCodecSupport(CODEC_CONFIG.h265)
  ]);
  const [vp8Software, vp9Software, av1Software] = await Promise.all([
    vp8Web ? Promise.resolve(false) : hasSoftwareDecoder('vp8'),
    vp9Web ? Promise.resolve(false) : hasSoftwareDecoder('vp9'),
    av1Web ? Promise.resolve(false) : hasSoftwareDecoder('av1')
  ]);
  return {
    vp8: vp8Web || vp8Software,
    vp9: vp9Web || vp9Software,
    av1: av1Web || av1Software,
    h264: h264Web,
    h265: h265Web
  };
}

async function hasSoftwareDecoder(codec: CodecType): Promise<boolean> {
  const config = SOFTWARE_DECODER_CONFIG[codec];
  if (!config) {
    return false;
  }
  let cached = SOFTWARE_DECODER_AVAILABILITY.get(codec);
  if (!cached) {
    cached = checkSoftwareDecoderAsset(config)
      .then(() => true)
      .catch(() => false);
    SOFTWARE_DECODER_AVAILABILITY.set(codec, cached);
  }
  return cached;
}

async function instantiateSoftwareDecoder(codec: CodecType): Promise<OgvDecoderModule> {
  const config = SOFTWARE_DECODER_CONFIG[codec];
  if (!config) {
    throw new Error(`software decoder is not available for ${codec}`);
  }
  const previous = SOFTWARE_DECODER_SCRIPT_QUEUES.get(codec) ?? Promise.resolve();
  const decoder = previous
    .catch(() => undefined)
    .then(() => loadSoftwareDecoderScript(config));
  const queue = decoder.then(
    () => undefined,
    () => undefined
  );
  SOFTWARE_DECODER_SCRIPT_QUEUES.set(codec, queue);
  void queue.then(() => {
    if (SOFTWARE_DECODER_SCRIPT_QUEUES.get(codec) === queue) {
      SOFTWARE_DECODER_SCRIPT_QUEUES.delete(codec);
    }
  });
  return decoder;
}

async function checkSoftwareDecoderAsset(config: SoftwareDecoderConfig): Promise<void> {
  const scriptUrl = softwareDecoderScriptUrl(config.scriptName);
  let scriptResponse = await fetchSoftwareDecoderAsset(scriptUrl, { method: 'HEAD' });
  if (scriptResponse.status === 405 || scriptResponse.status === 501) {
    scriptResponse = await fetchSoftwareDecoderAsset(scriptUrl);
    await scriptResponse.body?.cancel();
  }
  if (!scriptResponse.ok) {
    throw new Error(`failed to load ${config.scriptName}: ${scriptResponse.status}`);
  }

  const wasmName = config.scriptName.replace(/\.js$/, '.wasm');
  const wasmUrl = softwareDecoderScriptUrl(wasmName);
  let wasmResponse = await fetchSoftwareDecoderAsset(wasmUrl, { method: 'HEAD' });
  if (wasmResponse.status === 405 || wasmResponse.status === 501) {
    wasmResponse = await fetchSoftwareDecoderAsset(wasmUrl);
    await wasmResponse.body?.cancel();
  }
  if (!wasmResponse.ok) {
    throw new Error(`failed to load ${wasmName}: ${wasmResponse.status}`);
  }
}

async function fetchSoftwareDecoderAsset(
  url: string,
  init: RequestInit = {}
): Promise<Response> {
  const controller = new AbortController();
  const timeout = setTimeout(
    () => controller.abort(),
    SOFTWARE_DECODER_LOAD_TIMEOUT_MS
  );
  try {
    return await fetch(url, {
      ...init,
      cache: 'force-cache',
      credentials: 'same-origin',
      signal: controller.signal
    });
  } finally {
    clearTimeout(timeout);
  }
}

export function loadSoftwareDecoderScript(
  config: SoftwareDecoderConfig
): Promise<OgvDecoderModule> {
  if (typeof document === 'undefined') {
    return Promise.reject(new Error('software decoder requires a browser document'));
  }
  const scriptUrl = softwareDecoderScriptUrl(config.scriptName);
  const globalScope = globalThis as typeof globalThis & SoftwareDecoderGlobals;
  globalScope[config.globalName] = undefined;

  return new Promise((resolve, reject) => {
    const script = document.createElement('script');
    const timeout = setTimeout(
      () => fail(new Error(`timed out loading ${config.scriptName}`)),
      SOFTWARE_DECODER_LOAD_TIMEOUT_MS
    );
    const cleanup = () => {
      clearTimeout(timeout);
      script.onload = null;
      script.onerror = null;
      script.remove();
    };
    const fail = (error: Error) => {
      cleanup();
      reject(error);
    };

    script.async = true;
    script.src = scriptUrl;
    script.onload = () => {
      const exported = globalScope[config.globalName];
      let modulePromise: PromiseLike<OgvDecoderModule>;
      if (typeof exported === 'function') {
        try {
          modulePromise = (exported as SoftwareDecoderFactory)({
            locateFile: (path: string) => {
              return new URL(path, scriptUrl).toString();
            }
          });
        } catch (error: unknown) {
          fail(
            error instanceof Error
              ? error
              : new Error(`failed to initialize ${config.scriptName}`)
          );
          return;
        }
      } else if (exported && typeof (exported as any).then === 'function') {
        modulePromise = exported as PromiseLike<OgvDecoderModule>;
      } else {
        fail(new Error(`${config.scriptName} did not expose ${config.globalName}`));
        return;
      }
      Promise.resolve(modulePromise).then(
        (module) => {
          cleanup();
          resolve(module);
        },
        (error: unknown) => {
          fail(
            error instanceof Error
              ? error
              : new Error(`failed to initialize ${config.scriptName}`)
          );
        }
      );
    };
    script.onerror = () => {
      fail(new Error(`failed to load ${config.scriptName}`));
    };
    (document.head ?? document.documentElement).append(script);
  });
}

export function softwareDecoderScriptUrl(
  target: CodecType | SoftwareDecoderConfig['scriptName'] | string
): string {
  const normalized = typeof target === 'string' ? target.trim().toLowerCase() : '';
  let url: URL;
  switch (normalized) {
    case 'vp8':
    case 'ogv-decoder-video-vp8-wasm.js':
      url = new URL(
        /* @vite-ignore */ '../../ogvjs-1.8.6/ogv-decoder-video-vp8-wasm.js',
        import.meta.url
      );
      break;
    case 'ogv-decoder-video-vp8-wasm.wasm':
      url = new URL(
        /* @vite-ignore */ '../../ogvjs-1.8.6/ogv-decoder-video-vp8-wasm.wasm',
        import.meta.url
      );
      break;
    case 'vp9':
    case 'ogv-decoder-video-vp9-wasm.js':
      url = new URL(
        /* @vite-ignore */ '../../ogvjs-1.8.6/ogv-decoder-video-vp9-wasm.js',
        import.meta.url
      );
      break;
    case 'ogv-decoder-video-vp9-wasm.wasm':
      url = new URL(
        /* @vite-ignore */ '../../ogvjs-1.8.6/ogv-decoder-video-vp9-wasm.wasm',
        import.meta.url
      );
      break;
    case 'av1':
    case 'ogv-decoder-video-av1-wasm.js':
      url = new URL(
        /* @vite-ignore */ '../../ogvjs-1.8.6/ogv-decoder-video-av1-wasm.js',
        import.meta.url
      );
      break;
    case 'ogv-decoder-video-av1-wasm.wasm':
      url = new URL(
        /* @vite-ignore */ '../../ogvjs-1.8.6/ogv-decoder-video-av1-wasm.wasm',
        import.meta.url
      );
      break;
    default:
      throw new Error(`unknown software decoder target: ${String(target)}`);
  }
  if (typeof location !== 'undefined' && url.origin !== location.origin) {
    throw new Error(`refusing cross-origin software decoder: ${url.origin}`);
  }
  return url.toString();
}

async function detectCodecSupport(candidates: string[]): Promise<boolean> {
  if (typeof VideoDecoder === 'undefined') {
    return false;
  }
  for (const codec of candidates) {
    try {
      const supported = await VideoDecoder.isConfigSupported({
        codec,
        optimizeForLatency: true
      });
      if (supported.supported) {
        return true;
      }
    } catch {
      // ignore
    }
  }
  return false;
}

function fitSurfaceToPixelBudget(
  width: number,
  height: number,
  maxPixels: number
): { width: number; height: number } {
  let nextWidth = Math.max(1, Math.floor(width));
  let nextHeight = Math.max(1, Math.floor(height));
  if (
    !Number.isFinite(nextWidth) ||
    !Number.isFinite(nextHeight) ||
    !Number.isFinite(maxPixels) ||
    maxPixels <= 0
  ) {
    return { width: 1, height: 1 };
  }
  const pixels = nextWidth * nextHeight;
  if (pixels <= maxPixels) {
    return { width: nextWidth, height: nextHeight };
  }
  const scale = Math.sqrt(maxPixels / pixels);
  nextWidth = Math.max(1, Math.floor(nextWidth * scale));
  nextHeight = Math.max(1, Math.floor(nextHeight * scale));
  return { width: nextWidth, height: nextHeight };
}

function applySamplingPolicy(
  ctx: Canvas2dContext | DirectCanvasContext,
  sourceWidth: number,
  sourceHeight: number,
  targetWidth: number,
  targetHeight: number
): void {
  const downscale = targetWidth + 1 < sourceWidth || targetHeight + 1 < sourceHeight;
  const upscale = targetWidth > sourceWidth + 1 || targetHeight > sourceHeight + 1;
  const enableSmoothing = downscale || upscale;
  if (ctx.imageSmoothingEnabled !== enableSmoothing) {
    ctx.imageSmoothingEnabled = enableSmoothing;
  }
  if (enableSmoothing && 'imageSmoothingQuality' in ctx) {
    const quality: ImageSmoothingQuality = downscale ? 'high' : 'medium';
    if ((ctx as any).imageSmoothingQuality !== quality) {
      (ctx as any).imageSmoothingQuality = quality;
    }
  }
}

function getCanvasContext(
  canvas: OffscreenCanvas | HTMLCanvasElement
): Canvas2dContext | null {
  return canvas.getContext('2d', {
    alpha: false,
    desynchronized: true,
    willReadFrequently: true
  }) as Canvas2dContext | null;
}

function writeRgbaToCanvas(
  ctx: Canvas2dContext,
  width: number,
  height: number,
  rgba: Uint8Array
): void {
  if (typeof ImageData !== 'undefined') {
    ctx.putImageData(new ImageData(new Uint8ClampedArray(rgba), width, height), 0, 0);
    return;
  }
  const imageData = ctx.createImageData(width, height);
  imageData.data.set(
    rgba.subarray(0, Math.min(imageData.data.byteLength, rgba.byteLength))
  );
  ctx.putImageData(imageData, 0, 0);
}

function copyToArrayBuffer(data: Uint8Array): ArrayBuffer {
  const copy = new Uint8Array(data.byteLength);
  copy.set(data);
  return copy.buffer;
}

function yuvToRgba(frame: OgvFrameBuffer): Uint8Array {
  const { format, y, u, v } = frame;
  const cropLeft = format.cropLeft ?? 0;
  const cropTop = format.cropTop ?? 0;
  const width = format.cropWidth || format.width;
  const height = format.cropHeight || format.height;
  const chromaXShift = depower(format.width / format.chromaWidth);
  const chromaYShift = depower(format.height / format.chromaHeight);
  const rgba = new Uint8Array(width * height * 4);
  let offset = 0;
  for (let row = 0; row < height; row += 1) {
    const yRow = (cropTop + row) * y.stride;
    const uRow = ((cropTop + row) >> chromaYShift) * u.stride;
    const vRow = ((cropTop + row) >> chromaYShift) * v.stride;
    for (let col = 0; col < width; col += 1) {
      const yValue = y.bytes[yRow + cropLeft + col];
      const chromaCol = (cropLeft + col) >> chromaXShift;
      const cb = u.bytes[uRow + chromaCol];
      const cr = v.bytes[vRow + chromaCol];
      const scaled = 298 * yValue;
      rgba[offset++] = clampByte((scaled + 409 * cr - 57088) >> 8);
      rgba[offset++] = clampByte((scaled - 100 * cb - 208 * cr + 34816) >> 8);
      rgba[offset++] = clampByte((scaled + 516 * cb - 70912) >> 8);
      rgba[offset++] = 255;
    }
  }
  return rgba;
}

function depower(value: number): number {
  if (value <= 1) {
    return 0;
  }
  let shift = 0;
  let current = value;
  while (current > 1) {
    if (current % 2 !== 0) {
      throw new Error(`invalid chroma ratio: ${value}`);
    }
    current /= 2;
    shift += 1;
  }
  return shift;
}

function clampByte(value: number): number {
  if (value < 0) {
    return 0;
  }
  if (value > 255) {
    return 255;
  }
  return value;
}

function clamp(value: number, minValue: number, maxValue: number): number {
  if (!Number.isFinite(value)) {
    return minValue;
  }
  if (value < minValue) {
    return minValue;
  }
  if (value > maxValue) {
    return maxValue;
  }
  return value;
}

function isCanvas2dContext(value: unknown): value is Canvas2dContext {
  if (value === null || typeof value !== 'object') {
    return false;
  }
  return 'drawImage' in value && 'getImageData' in value;
}

function isDirectCanvasContext(value: unknown): value is DirectCanvasContext {
  if (value === null || typeof value !== 'object') {
    return false;
  }
  return 'drawImage' in value && 'clearRect' in value;
}
