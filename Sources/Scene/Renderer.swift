import Metal
import QuartzCore

/// Draws what the engine worked out: the battery number, the solids that hide what is behind them, then the lines
/// (app.js, `draw`). It decides nothing. Main thread only.
/// With three frames under way the next one is left out instead of waited for. Asking for something to draw on can still
/// wait, up to a second if the screen holds all it has. So that comes last, when everything else is ready.
final class Renderer {
    let device: MTLDevice

    private let queue: MTLCommandQueue
    private let linePipeline, solidPipeline, figurePipeline: MTLRenderPipelineState
    /// Solids write depth. Lines on the bike only ask for it. The rest does not care.
    private let writesDepth, readsDepth, noDepth: MTLDepthStencilState

    private let bikeLines, solids: MTLBuffer
    private let bikeLineCount, cornerCount: Int

    private static let framesUnderWay = 3
    /// The moving lines of three frames, so the GPU can read one while the next is written.
    private let movingLines: [MTLBuffer]
    private var turn = 0
    private let free = DispatchSemaphore(value: Renderer.framesUnderWay)

    private let pass = MTLRenderPassDescriptor()
    private var size = CGSize.zero
    private var picture: FigurePicture?
    private var lastFrame: MTLCommandBuffer?

    static let pixelFormat = MTLPixelFormat.bgra8Unorm
    private static let depthFormat = MTLPixelFormat.depth32Float
    private static let samples = 4

    /// Nil when there is no usable GPU. The app then goes on without the drawing.
    init?(model: BikeModel = .shared) {
        guard let device = MTLCreateSystemDefaultDevice(), device.supportsTextureSampleCount(Self.samples),
              let queue = device.makeCommandQueue(), let library = device.makeDefaultLibrary() else { return nil }

        func pipeline(_ name: String, blends: Bool) -> MTLRenderPipelineState? {
            let d = MTLRenderPipelineDescriptor()
            d.vertexFunction = library.makeFunction(name: name + "Vertex")
            d.fragmentFunction = library.makeFunction(name: name + "Fragment")
            // Without this check a missing function would be an exception, not an error.
            guard d.vertexFunction != nil && d.fragmentFunction != nil else { return nil }
            d.rasterSampleCount = Self.samples
            d.depthAttachmentPixelFormat = Self.depthFormat
            let color: MTLRenderPipelineColorAttachmentDescriptor = d.colorAttachments[0]
            color.pixelFormat = Self.pixelFormat
            color.isBlendingEnabled = blends
            color.sourceRGBBlendFactor = .one
            color.sourceAlphaBlendFactor = .one
            color.destinationRGBBlendFactor = .oneMinusSourceAlpha
            color.destinationAlphaBlendFactor = .oneMinusSourceAlpha
            return try? device.makeRenderPipelineState(descriptor: d)
        }
        func depth(_ compare: MTLCompareFunction, writes: Bool) -> MTLDepthStencilState? {
            let d = MTLDepthStencilDescriptor()
            d.depthCompareFunction = compare
            d.isDepthWriteEnabled = writes
            return device.makeDepthStencilState(descriptor: d)
        }
        let room = SceneLines.limit * MemoryLayout<LineInstance>.stride
        let movingLines = (0..<Self.framesUnderWay).compactMap { _ in device.makeBuffer(length: room) }
        guard movingLines.count == Self.framesUnderWay,
              let line = pipeline("line", blends: true), let solid = pipeline("solid", blends: false),
              let figure = pipeline("figure", blends: true),
              let writes = depth(.less, writes: true), let reads = depth(.less, writes: false),
              let none = depth(.always, writes: false),
              let bikeLines = device.makeBuffer(bytes: model.lines,
                                                length: model.lines.count * MemoryLayout<LineInstance>.stride),
              let solids = device.makeBuffer(bytes: model.triangles,
                                             length: model.triangles.count * MemoryLayout<MeshVertex>.stride)
        else { return nil }
        self.device = device
        self.queue = queue
        self.movingLines = movingLines
        linePipeline = line
        solidPipeline = solid
        figurePipeline = figure
        writesDepth = writes
        readsDepth = reads
        noDepth = none
        self.bikeLines = bikeLines
        self.solids = solids
        bikeLineCount = model.lines.count
        cornerCount = model.triangles.count

        let color: MTLRenderPassColorAttachmentDescriptor = pass.colorAttachments[0]
        color.loadAction = .clear
        color.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        color.storeAction = .multisampleResolve
        pass.depthAttachment.loadAction = .clear
        pass.depthAttachment.clearDepth = 1
        pass.depthAttachment.storeAction = .dontCare
    }

    /// False when nothing was drawn: the GPU is behind, or there is nothing to draw on.
    @discardableResult
    func draw(_ engine: SceneEngine, _ figure: BatteryFigure, on layer: CAMetalLayer) -> Bool {
        guard free.wait(timeout: .now()) == .success else { return false }
        guard fit(layer.drawableSize) else {
            free.signal()
            return false
        }
        let lines = movingLines[turn], count = copyMovingLines(of: engine, to: lines)
        let picture = self.picture(of: figure)
        var uniforms = ShaderUniforms(engine, pixels: SIMD2(Float(size.width), Float(size.height)),
                                      scale: Float(layer.contentsScale))
        if let picture { uniforms.show(figure, picture.shape) }

        guard let commands = queue.makeCommandBuffer(), let drawable = layer.nextDrawable() else {
            free.signal()
            return false
        }
        // The last frame of a view that is gone may still be under way, so the counter is held on its own.
        commands.addCompletedHandler { [free] _ in free.signal() }
        pass.colorAttachments[0].resolveTexture = drawable.texture
        // Held on to, the screen would be one picture short.
        defer { pass.colorAttachments[0].resolveTexture = nil }
        let encoder = commands.makeRenderCommandEncoder(descriptor: pass)
        if let encoder {
            encode(engine, uniforms, picture, lines, count, encoder)
            encoder.endEncoding()
            commands.present(drawable)
        }
        commands.commit()
        lastFrame = commands
        turn = (turn + 1) % Self.framesUnderWay
        #if targetEnvironment(simulator)
        if encoder != nil { LoopTiming.frames += 1 }
        #endif
        return encoder != nil
    }

    /// Before the app goes to the background: what was handed in must be with the GPU by then, or it is refused.
    func finishHandingIn() {
        lastFrame?.waitUntilScheduled()
        lastFrame = nil
    }

    private func encode(_ engine: SceneEngine, _ uniforms: ShaderUniforms, _ picture: FigurePicture?, _ moving: MTLBuffer,
                        _ count: Int, _ encoder: MTLRenderCommandEncoder) {
        set(uniforms, encoder)
        engine.partMatrices.withUnsafeBytes { set($0, 2, encoder) }
        engine.dim.withUnsafeBytes { set($0, 3, encoder) }

        if let picture {
            encoder.setRenderPipelineState(figurePipeline)
            encoder.setDepthStencilState(noDepth)
            encoder.setFragmentTexture(picture.texture, index: 0)
            encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4)
        }

        // Pushed back a little, so the lines that lie on them are in front.
        encoder.setRenderPipelineState(solidPipeline)
        encoder.setDepthStencilState(writesDepth)
        encoder.setDepthBias(2, slopeScale: 1, clamp: 0)
        encoder.setVertexBuffer(solids, offset: 0, index: 0)
        encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: cornerCount)
        encoder.setDepthBias(0, slopeScale: 0, clamp: 0)

        encoder.setRenderPipelineState(linePipeline)
        encoder.setDepthStencilState(readsDepth)
        drawLines(bikeLines, 0..<bikeLineCount, encoder)
        let over = min(engine.overStart, count)
        drawLines(moving, 0..<over, encoder)
        if over < count {
            set(uniforms.overTheBike, encoder)
            encoder.setDepthStencilState(noDepth)
            drawLines(moving, over..<count, encoder)
        }
    }

    /// In a function of its own, so the engine's array is let go before its next step. Held longer, the engine would
    /// have to make a new one for every frame.
    private func copyMovingLines(of engine: SceneEngine, to buffer: MTLBuffer) -> Int {
        engine.dynamicLines.withUnsafeBytes { bytes -> Int in
            let length = min(bytes.count, buffer.length)
            if let from = bytes.baseAddress { buffer.contents().copyMemory(from: from, byteCount: length) }
            return length / MemoryLayout<LineInstance>.stride
        }
    }

    /// The offset picks the first line. A base instance would ask more of the GPU than the simulator's can do.
    private func drawLines(_ buffer: MTLBuffer, _ range: Range<Int>, _ encoder: MTLRenderCommandEncoder) {
        guard !range.isEmpty else { return }
        encoder.setVertexBuffer(buffer, offset: range.lowerBound * MemoryLayout<LineInstance>.stride, index: 0)
        encoder.drawPrimitives(type: .triangleStrip, vertexStart: 0, vertexCount: 4, instanceCount: range.count)
    }

    private func set(_ uniforms: ShaderUniforms, _ encoder: MTLRenderCommandEncoder) {
        withUnsafeBytes(of: uniforms) {
            set($0, 1, encoder)
            if let from = $0.baseAddress { encoder.setFragmentBytes(from, length: $0.count, index: 1) }
        }
    }

    private func set(_ bytes: UnsafeRawBufferPointer, _ index: Int, _ encoder: MTLRenderCommandEncoder) {
        if let from = bytes.baseAddress { encoder.setVertexBytes(from, length: bytes.count, index: index) }
    }

    private func picture(of figure: BatteryFigure) -> FigurePicture? {
        guard let percent = figure.percent, figure.opacity > 0 else { return nil }
        if picture?.percent != percent { picture = FigurePicture(percent, device: device) }
        return picture
    }

    /// The textures with four samples a pixel. They only live while a frame is drawn, so a phone never stores them.
    private func fit(_ wanted: CGSize) -> Bool {
        guard wanted.width >= 1 && wanted.height >= 1 else { return false }
        if wanted == size { return true }
        func texture(_ format: MTLPixelFormat) -> MTLTexture? {
            let d = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: format, width: Int(wanted.width),
                                                             height: Int(wanted.height), mipmapped: false)
            d.textureType = .type2DMultisample
            d.sampleCount = Self.samples
            d.usage = .renderTarget
            #if targetEnvironment(simulator)
            d.storageMode = .private
            #else
            d.storageMode = .memoryless
            #endif
            return device.makeTexture(descriptor: d)
        }
        guard let color = texture(Self.pixelFormat), let depth = texture(Self.depthFormat) else { return false }
        pass.colorAttachments[0].texture = color
        pass.depthAttachment.texture = depth
        size = wanted
        return true
    }
}
