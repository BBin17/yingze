import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import CameraCull

@Suite("软件内照片分类")
struct PhotoCollectionTests {
    @Test("原始像素缩放按屏幕像素密度计算")
    func focusZoomUsesBackingScale() {
        let scale = FocusZoom.scale(
            pixelWidth: 6_000,
            pixelHeight: 4_000,
            viewportWidth: 1_000,
            viewportHeight: 800,
            backingScale: 2
        )
        #expect(abs(scale - 3) < 0.001)
        #expect(FocusZoom.scale(
            pixelWidth: nil,
            pixelHeight: nil,
            viewportWidth: 1_000,
            viewportHeight: 800,
            backingScale: 2
        ) == 1)
    }

    @Test("双图以各自的原始像素尺寸显示并对齐屏幕像素", arguments: [CGFloat(1), CGFloat(2)])
    func comparisonActualPixelsUseEachImageSize(backingScale: CGFloat) {
        let leftViewport = CGRect(x: 67.25, y: 12.25, width: 345.5, height: 401)
        let rightViewport = leftViewport.offsetBy(dx: 350.5, dy: 0)
        let leftPixels = CGSize(width: 8_001, height: 4_000)
        let rightPixels = CGSize(width: 111, height: 231)
        let pan = CGSize(width: 26, height: -13)

        for (image, viewport) in [(leftPixels, leftViewport), (rightPixels, rightViewport)] {
            let centerFrame = FocusZoom.actualPixelFrame(
                imageSize: image, viewport: viewport, backingScale: backingScale, offset: .zero
            )
            let pannedFrame = FocusZoom.actualPixelFrame(
                imageSize: image, viewport: viewport, backingScale: backingScale, offset: pan
            )
            #expect(pannedFrame.width * backingScale == image.width)
            #expect(pannedFrame.height * backingScale == image.height)
            let screenLeft = (pannedFrame.minX + viewport.minX) * backingScale
            let screenTop = (pannedFrame.minY + viewport.minY) * backingScale
            #expect(screenLeft == screenLeft.rounded())
            #expect(screenTop == screenTop.rounded())
            #expect(pannedFrame.minX - centerFrame.minX == pan.width)
            #expect(pannedFrame.minY - centerFrame.minY == pan.height)
        }
    }

    @Test("刷新项目保留原有选片状态并接纳新照片")
    func refreshMergePreservesSessionState() {
        var saved = group(.reject)
        saved.id = "existing"
        saved.fileIdentity = PhotoGroupIdentity(
            jpeg: PhotoFileIdentity(inode: 42, size: 100, createdAt: 0, modifiedAt: 0)
        )
        saved.rating = 5
        saved.colorLabel = .blue
        saved.operationState = .archived

        var rescanned = group(.undecided)
        rescanned.id = "existing"
        rescanned.fileIdentity = saved.fileIdentity
        rescanned.rating = 2
        rescanned.colorLabel = .red
        var newGroup = group(.undecided)
        newGroup.id = "new"
        newGroup.rating = 3
        newGroup.colorLabel = .green

        var session = CullSession.empty
        session.groups = [saved]
        ProjectRefreshMerger.merge(scanned: [rescanned, newGroup], into: &session)
        let merged = session.groups
        #expect(merged.count == 2)
        #expect(merged[0].pickState == .reject)
        #expect(merged[0].rating == 5)
        #expect(merged[0].colorLabel == .blue)
        #expect(merged[0].operationState == .archived)
        #expect(merged[1].rating == 3)
        #expect(merged[1].colorLabel == .green)
    }

    @Test("选片显示全部未淘汰照片，废片单独显示")
    func filtersByPickState() {
        let undecided = group(.undecided)
        let picked = group(.keep)
        let rejected = group(.reject)

        #expect(PhotoCollection.available.includes(undecided))
        #expect(PhotoCollection.available.includes(picked))
        #expect(!PhotoCollection.available.includes(rejected))
        #expect(PhotoCollection.rejected.includes(rejected))
        #expect(!PhotoCollection.rejected.includes(undecided))
        #expect(!PhotoCollection.rejected.includes(picked))
    }

    @Test("颜色标签使用中文显示名称")
    func colorLabelsUseChineseTitles() {
        #expect(ColorLabel.none.title == "无颜色")
        #expect(ColorLabel.red.title == "红色")
        #expect(ColorLabel.yellow.title == "黄色")
        #expect(ColorLabel.green.title == "绿色")
        #expect(ColorLabel.blue.title == "蓝色")
        #expect(ColorLabel.purple.title == "紫色")
    }

    @Test("预览模式在速度与 RAW 质量之间自动选源")
    func previewModeSelectsRenderedOrRawSource() {
        let jpg = URL(fileURLWithPath: "/tmp/TEST.JPG")
        let heic = URL(fileURLWithPath: "/tmp/TEST.HEIC")
        let raw = URL(fileURLWithPath: "/tmp/TEST.ARW")
        let paired = PhotoGroup(id: "paired", baseName: "TEST", jpegURL: jpg, heicURL: heic, rawURL: raw, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil)
        let rawOnly = PhotoGroup(id: "raw", baseName: "RAW_ONLY", jpegURL: nil, rawURL: raw, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil)

        #expect(paired.previewURL(for: .fast) == jpg)
        #expect(paired.previewURL(for: .standard) == jpg)
        #expect(paired.previewURL(for: .highQuality) == raw)
        #expect(paired.previewURL(for: .original) == raw)
        #expect(paired.previewFormat(for: .highQuality) == "ARW")
        #expect(rawOnly.previewURL(for: .fast) == raw)
    }

    @Test("筛选同类取或且跨类别取且")
    func bridgeStyleFilterMatching() {
        var redThree = group(.undecided)
        redThree.rating = 3
        redThree.colorLabel = .red
        var blueFive = group(.undecided)
        blueFive.rating = 5
        blueFive.colorLabel = .blue

        #expect(redThree.matches(ratings: [3, 5], colors: []))
        #expect(blueFive.matches(ratings: [3, 5], colors: []))
        #expect(redThree.matches(ratings: [3, 5], colors: [.red]))
        #expect(!blueFive.matches(ratings: [3, 5], colors: [.red]))
        #expect(redThree.matches(ratings: [], colors: []))
    }

    @Test("标准模式读取 JPG/HEIC 原图，高质量和原图模式优先 RAW")
    func previewModesUseExpectedSourcesAndResolution() {
        #expect(PreviewMode.fast.previewPixelSize == 2_048)
        #expect(PreviewMode.standard.previewPixelSize == 0)
        #expect(PreviewMode.highQuality.previewPixelSize == 6_144)
        #expect(PreviewMode.original.thumbnailPixelSize == 2_048)
        #expect(PreviewMode.original.previewPixelSize == 0)
        #expect(PreviewMode.highQuality.prefersRaw)
        #expect(PreviewMode.original.prefersRaw)
        #expect(!PreviewMode.standard.prefersRaw)
    }

    @Test("标准模式的 RAW 先适合窗口，放大后仍读取原始像素")
    func standardRawPreviewKeepsFullResolutionForZoom() {
        let raw = URL(fileURLWithPath: "/tmp/PHOTO.ARW")
        let jpeg = URL(fileURLWithPath: "/tmp/PHOTO.JPG")
        #expect(PreviewMode.standard.previewPixelSize(for: raw, fittingWindow: true) == 2_048)
        #expect(PreviewMode.standard.previewPixelSize(for: raw, fittingWindow: false) == 0)
        #expect(PreviewMode.standard.previewPixelSize(for: jpeg, fittingWindow: true) == 0)
        #expect(PreviewMode.original.previewPixelSize(for: raw, fittingWindow: true) == 0)
        #expect(PreviewMode.highQuality.previewPixelSize(for: raw, fittingWindow: true) == 6_144)
    }

    @Test("来源文件恢复后，同一路径的失败预览可以重新加载")
    @MainActor
    func retriesPreviewAfterSourceReturns() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appendingPathComponent("restored.jpg")
        #expect(await ImageCache.shared.image(for: url, maxPixelSize: 1_024) == nil)

        let context = try #require(CGContext(
            data: nil, width: 24, height: 16, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let image = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))

        let retried = try #require(await ImageCache.shared.image(for: url, maxPixelSize: 1_024))
        #expect(retried.size == CGSize(width: 24, height: 16))
    }

    @Test("原图解码应用相机 EXIF 方向")
    @MainActor
    func originalPreviewAppliesEXIFOrientation() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let url = directory.appendingPathComponent("portrait.jpg")

        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let context = try #require(CGContext(
            data: nil,
            width: 80,
            height: 40,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.setFillColor(CGColor(red: 0.2, green: 0.5, blue: 0.8, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 80, height: 40))
        let sourceImage = try #require(context.makeImage())
        let destination = try #require(CGImageDestinationCreateWithURL(url as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, sourceImage, [kCGImagePropertyOrientation: 8] as CFDictionary)
        #expect(CGImageDestinationFinalize(destination))

        let decoded = try #require(await ImageCache.shared.image(for: url, maxPixelSize: 0))
        #expect(decoded.size.width == 40)
        #expect(decoded.size.height == 80)
    }

    private func group(_ state: PickState) -> PhotoGroup {
        PhotoGroup(id: UUID().uuidString, baseName: "TEST", jpegURL: nil, rawURL: nil, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil, pickState: state)
    }
}

@Suite("多项目会话")
struct ProjectSessionTests {
    @Test("项目摘要保存前三张可用照片作为堆叠封面")
    func projectSummaryBuildsCoverStack() {
        let source = URL(fileURLWithPath: "/tmp/source")
        let first = URL(fileURLWithPath: "/tmp/FIRST.JPG")
        let second = URL(fileURLWithPath: "/tmp/SECOND.ARW")
        let rejected = URL(fileURLWithPath: "/tmp/REJECTED.JPG")
        let third = URL(fileURLWithPath: "/tmp/THIRD.HEIC")
        let fourth = URL(fileURLWithPath: "/tmp/FOURTH.JPG")
        let fifth = URL(fileURLWithPath: "/tmp/FIFTH.ARW")
        let session = CullSession(
            sourceURL: source,
            destinationURL: nil,
            projectName: "封面测试",
            groups: [
                PhotoGroup(id: "1", baseName: "FIRST", jpegURL: first, rawURL: nil, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil),
                PhotoGroup(id: "2", baseName: "SECOND", jpegURL: nil, rawURL: second, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil),
                PhotoGroup(id: "3", baseName: "REJECTED", jpegURL: rejected, rawURL: nil, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil, pickState: .reject),
                PhotoGroup(id: "4", baseName: "THIRD", jpegURL: nil, heicURL: third, rawURL: nil, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil),
                PhotoGroup(id: "5", baseName: "FOURTH", jpegURL: fourth, rawURL: nil, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil),
                PhotoGroup(id: "6", baseName: "FIFTH", jpegURL: nil, rawURL: fifth, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil)
            ],
            selectedGroupID: "1",
            updatedAt: .now
        )

        let summary = ProjectSummary(id: UUID(), session: session)
        #expect(summary.coverURLs == [first, third, fifth])
    }

    @Test("旧会话迁移后可新增切换重命名和移除项目")
    @MainActor
    func migratesLegacySessionAndManagesMultipleProjects() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CameraCullProjects-\(UUID().uuidString)", isDirectory: true)
        let firstSource = root.appendingPathComponent("first", isDirectory: true)
        let secondSource = root.appendingPathComponent("second", isDirectory: true)
        try FileManager.default.createDirectory(at: firstSource, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: secondSource, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let firstJPG = firstSource.appendingPathComponent("FIRST.JPG")
        let secondJPG = secondSource.appendingPathComponent("SECOND.JPG")
        try Data("first".utf8).write(to: firstJPG)
        try Data("second".utf8).write(to: secondJPG)
        var firstGroup = PhotoGroup(
            id: "first", baseName: "FIRST", jpegURL: firstJPG, rawURL: nil, xmpURL: nil,
            captureDate: nil, pixelWidth: 1, pixelHeight: 1
        )
        firstGroup.analysis = PhotoAnalysis(
            modelVersion: 1,
            sceneID: "legacy-scene",
            sharpnessScore: 0.9,
            exposureScore: 0.9,
            faceCount: 0,
            overallScore: 0.9,
            recommendation: .recommended,
            reasons: ["旧模型结果"],
            analyzedAt: .now
        )
        let legacy = CullSession(
            sourceURL: firstSource,
            destinationURL: nil,
            projectName: "旧项目",
            groups: [firstGroup],
            selectedGroupID: firstGroup.id,
            updatedAt: .now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacy).write(to: root.appendingPathComponent("CurrentSession.json"), options: .atomic)

        let store = SessionStore(storageDirectory: root)
        #expect(store.projects.count == 1)
        #expect(store.session.projectName == "旧项目")
        #expect(store.session.groups.first?.analysis == nil)

        store.openSource(secondSource, projectName: "第二次拍摄")
        for _ in 0..<200 where store.isIndexing {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(!store.isIndexing)
        #expect(store.projects.count == 2)
        #expect(store.session.projectName == "第二次拍摄")
        #expect(store.existingProjectID(for: secondSource) != nil)

        let firstProject = try #require(store.projects.first(where: { $0.sourceURL == firstSource }))
        let secondProject = try #require(store.projects.first(where: { $0.sourceURL == secondSource }))
        store.renameProject(firstProject.id, to: "第一次拍摄")
        store.continueProject(firstProject.id)
        #expect(store.session.projectName == "第一次拍摄")
        #expect(store.session.sourceURL == firstSource)
        #expect(store.session.groups.first?.analysis == nil)

        let restored = SessionStore(storageDirectory: root)
        #expect(restored.projects.count == 2)
        #expect(restored.session.projectName == "第一次拍摄")
        #expect(restored.session.groups.first?.analysis == nil)
        restored.removeProject(secondProject.id)
        #expect(restored.projects.count == 1)
        #expect(FileManager.default.fileExists(atPath: secondJPG.path))
    }

    @Test("项目会话损坏时从备份恢复并提示")
    @MainActor
    func restoresDamagedSessionFromBackup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CameraCullRecovery-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("photos")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let group = PhotoGroup(id: "one", baseName: "ONE", jpegURL: nil, rawURL: nil, xmpURL: nil, captureDate: nil, pixelWidth: nil, pixelHeight: nil, rating: 4, pickState: .keep)
        let legacy = CullSession(sourceURL: source, destinationURL: nil, projectName: "恢复测试", groups: [group], selectedGroupID: "one", updatedAt: .now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacy).write(to: root.appendingPathComponent("CurrentSession.json"))
        let initial = SessionStore(storageDirectory: root)
        let id = try #require(initial.currentProjectID)
        let record = root.appendingPathComponent("Projects/\(id.uuidString).json")
        #expect(FileManager.default.fileExists(atPath: record.appendingPathExtension("backup").path))
        try Data("invalid json".utf8).write(to: record)

        let restored = SessionStore(storageDirectory: root)
        #expect(restored.session.projectName == "恢复测试")
        #expect(restored.session.groups.first?.rating == 4)
        #expect(restored.presentedError?.contains("备份恢复") == true)
        #expect(try Data(contentsOf: record) == Data("invalid json".utf8))
    }

    @Test("切换项目后，上一项目的扫描结果不会串入当前项目")
    @MainActor
    func switchingProjectsDiscardsPreviousScan() async throws {
        let root = try temporaryScanDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let first = try makeScanSource(in: root, named: "First", photos: ["A"])
        let second = try makeScanSource(in: root, named: "Second", photos: ["B"])
        let storage = root.appendingPathComponent("Sessions", isDirectory: true)
        let store = SessionStore(storageDirectory: storage)

        store.openSource(first, projectName: "A 项目")
        try await waitForScan(store)
        let firstID = try #require(store.currentProjectID)
        store.openSource(second, projectName: "B 项目")
        try await waitForScan(store)
        let secondID = try #require(store.currentProjectID)
        store.setRating(3)
        store.continueProject(firstID)

        store.refreshProject()
        try #require(store.isIndexing)
        store.showProjectHome()
        store.continueProject(secondID)
        #expect(!store.isIndexing)
        try await waitForScan(store)

        #expect(store.currentProjectID == secondID)
        #expect(store.session.sourceURL == second)
        #expect(store.groups.map(\.baseName) == ["B"])
        #expect(store.groups.first?.rating == 3)
        store.showProjectHome()
        let reopened = SessionStore(storageDirectory: storage)
        #expect(reopened.groups.map(\.baseName) == ["B"])
        #expect(reopened.groups.first?.rating == 3)
        reopened.continueProject(firstID)
        #expect(reopened.groups.map(\.baseName) == ["A"])
    }

    @Test("刷新保留扫描期间的新评分、精选、颜色和选择")
    @MainActor
    func refreshingKeepsEditsMadeDuringScan() async throws {
        let root = try temporaryScanDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeScanSource(in: root, named: "Source", photos: ["A", "B"])
        let storage = root.appendingPathComponent("Sessions", isDirectory: true)
        let store = SessionStore(storageDirectory: storage)
        store.openSource(source, projectName: "刷新测试")
        try await waitForScan(store)
        let editedID = try #require(store.groups.first { $0.baseName == "B" }?.id)
        try Data().write(to: source.appendingPathComponent("C.JPG"))

        store.refreshProject()
        try #require(store.isIndexing)
        store.selectPhotos(editedID)
        store.setRating(4)
        store.setColor(.green)
        store.setPickState(.keep)
        try await waitForScan(store)

        #expect(store.groups.map(\.baseName) == ["A", "B", "C"])
        #expect(store.selectedGroup?.id == editedID)
        #expect(store.multiSelectedIDs == [editedID])
        #expect(store.selectedGroup?.rating == 4)
        #expect(store.selectedGroup?.colorLabel == .green)
        #expect(store.selectedGroup?.pickState == .keep)
        store.showProjectHome()
        let reopened = SessionStore(storageDirectory: storage)
        #expect(reopened.groups.first { $0.id == editedID }?.rating == 4)
    }

    @Test("后台读取照片元数据时保留刚修改的评分")
    @MainActor
    func metadataLoadKeepsRatingChanges() async throws {
        let root = try temporaryScanDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeScanSource(in: root, named: "Source", photos: ["A"])
        let store = SessionStore(storageDirectory: root.appendingPathComponent("Sessions", isDirectory: true))
        store.openSource(source, projectName: "评分测试")
        try await waitForScan(store)
        let group = try #require(store.selectedGroup)
        try #require(!group.hasCaptureMetadata)
        let context = try #require(CGContext(
            data: nil, width: 16, height: 10, bitsPerComponent: 8, bytesPerRow: 0,
            space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue
        ))
        let image = try #require(context.makeImage())
        let file = source.appendingPathComponent("A.JPG")
        let destination = try #require(CGImageDestinationCreateWithURL(file as CFURL, UTType.jpeg.identifier as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, nil)
        try #require(CGImageDestinationFinalize(destination))

        store.focus(group.id)
        store.setRating(4)
        let deadline = ContinuousClock.now + .seconds(5)
        while store.selectedGroup?.hasCaptureMetadata != true, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        #expect(store.selectedGroup?.pixelWidth == 16)
        #expect(store.selectedGroup?.rating == 4)
    }

    @Test("来源目录断开时刷新报错并保留记录，恢复后可以重试")
    @MainActor
    func unavailableSourceDoesNotClearSavedProject() async throws {
        let root = try temporaryScanDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeScanSource(in: root, named: "Source", photos: ["A"])
        let unavailable = root.appendingPathComponent("Disconnected", isDirectory: true)
        let storage = root.appendingPathComponent("Sessions", isDirectory: true)
        let store = SessionStore(storageDirectory: storage)
        store.openSource(source, projectName: "来源断开测试")
        try await waitForScan(store)
        store.setRating(5)
        store.setColor(.red)
        store.setPickState(.keep)
        store.showProjectHome()
        let projectID = try #require(store.currentProjectID)
        store.continueProject(projectID)
        let previousGroups = store.groups
        try FileManager.default.moveItem(at: source, to: unavailable)

        store.refreshProject()
        try await waitForScan(store)
        #expect(store.presentedError?.contains(source.path) == true)
        #expect(store.progressMessage == "刷新未完成")
        #expect(store.groups == previousGroups)
        store.showProjectHome()
        let reopened = SessionStore(storageDirectory: storage)
        #expect(reopened.groups == previousGroups)

        try FileManager.default.moveItem(at: unavailable, to: source)
        try Data().write(to: source.appendingPathComponent("B.JPG"))
        reopened.continueProject(projectID)
        reopened.refreshProject()
        try await waitForScan(reopened)
        #expect(reopened.presentedError == nil)
        #expect(reopened.groups.map(\.baseName) == ["A", "B"])
        #expect(reopened.groups.first == previousGroups.first)
    }

    @Test("子目录移走再放回并重开项目时恢复原照片的标记", arguments: [false, true])
    @MainActor
    func restoringSubdirectoryAfterReopeningKeepsMarks(legacyProject: Bool) async throws {
        let root = try temporaryScanDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeScanSource(in: root, named: "Source", photos: ["B"])
        let subdirectory = try makeScanSource(in: source, named: "Card01", photos: ["A"])
        let offline = root.appendingPathComponent("Offline", isDirectory: true)
        let storage = root.appendingPathComponent("Sessions", isDirectory: true)
        let store = SessionStore(storageDirectory: storage)
        store.openSource(source, projectName: "子目录恢复测试")
        try await waitForScan(store)

        let photoID = try #require(store.groups.first { $0.baseName == "A" }?.id)
        store.focus(photoID)
        store.setRating(5)
        store.setColor(.red)
        store.setPickState(.keep)
        let projectID = try #require(store.currentProjectID)
        if legacyProject {
            var oldRecord = store.session
            oldRecord.missingGroups = nil
            for index in oldRecord.groups.indices {
                oldRecord.groups[index].fileIdentity = nil
            }
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let recordURL = storage.appendingPathComponent("Projects/\(projectID.uuidString).json")
            try encoder.encode(oldRecord).write(to: recordURL, options: .atomic)
            store.continueProject(projectID)
        }
        try FileManager.default.moveItem(at: subdirectory, to: offline)
        store.refreshProject()
        try await waitForScan(store)
        #expect(store.presentedError == nil)
        #expect(store.groups.map(\.baseName) == ["B"])

        let reopened = SessionStore(storageDirectory: storage)
        reopened.continueProject(projectID)
        #expect(reopened.groups.map(\.baseName) == ["B"])
        try FileManager.default.moveItem(at: offline, to: subdirectory)
        reopened.refreshProject()
        try await waitForScan(reopened)

        let restored = SessionStore(storageDirectory: storage)
        restored.continueProject(projectID)
        let photo = try #require(restored.groups.first { $0.id == photoID })
        #expect(photo.rating == 5)
        #expect(photo.colorLabel == .red)
        #expect(photo.pickState == .keep)
    }

    @Test("刷新和撤销均不会给同路径同名的新照片套用旧标记")
    @MainActor
    func sameNameReplacementDoesNotInheritMarks() async throws {
        let root = try temporaryScanDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = try makeScanSource(in: root, named: "Source", photos: [])
        let photoURL = source.appendingPathComponent("A.JPG")
        try Data("old".utf8).write(to: photoURL)
        let originalDate = try #require(photoURL.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate)
        let storage = root.appendingPathComponent("Sessions", isDirectory: true)
        let store = SessionStore(storageDirectory: storage)
        store.openSource(source, projectName: "同名照片测试")
        try await waitForScan(store)
        store.setRating(4)
        store.setColor(.blue)
        store.setPickState(.keep)

        let original = root.appendingPathComponent("Original.JPG")
        try FileManager.default.moveItem(at: photoURL, to: original)
        try Data("new".utf8).write(to: photoURL)
        try FileManager.default.setAttributes([.modificationDate: originalDate], ofItemAtPath: photoURL.path)
        store.refreshProject()
        try await waitForScan(store)
        let replacement = try #require(store.groups.first)
        #expect(replacement.rating == 0)
        #expect(replacement.colorLabel == .none)
        #expect(replacement.pickState == .undecided)
        store.undo()
        #expect(store.groups.first == replacement)
        let projectID = try #require(store.currentProjectID)

        let reopened = SessionStore(storageDirectory: storage)
        reopened.continueProject(projectID)
        #expect(reopened.groups.first == replacement)
        try FileManager.default.removeItem(at: photoURL)
        try FileManager.default.moveItem(at: original, to: photoURL)
        reopened.refreshProject()
        try await waitForScan(reopened)
        let restored = try #require(reopened.groups.first)
        #expect(restored.rating == 4)
        #expect(restored.colorLabel == .blue)
        #expect(restored.pickState == .keep)
    }

    @Test("项目索引丢失时从备份恢复")
    @MainActor
    func restoresMissingIndexFromBackup() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CameraCullMissingIndex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let legacy = CullSession(sourceURL: root, destinationURL: nil, projectName: "索引恢复", groups: [], selectedGroupID: nil, updatedAt: .now)
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacy).write(to: root.appendingPathComponent("CurrentSession.json"))
        let initial = SessionStore(storageDirectory: root)
        #expect(initial.projects.count == 1)
        try FileManager.default.removeItem(at: root.appendingPathComponent("Projects.json"))
        let restored = SessionStore(storageDirectory: root)
        #expect(restored.projects.count == 1)
        #expect(restored.session.projectName == "索引恢复")
        #expect(restored.presentedError?.contains("备份恢复") == true)
    }

    @Test("项目索引和备份均损坏时提示并阻止覆盖")
    @MainActor
    func blocksWritesWhenIndexCannotBeRecovered() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CameraCullBrokenIndex-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let index = root.appendingPathComponent("Projects.json")
        let broken = Data("broken index".utf8)
        try broken.write(to: index)
        try Data("broken backup".utf8).write(to: index.appendingPathExtension("backup"))
        let store = SessionStore(storageDirectory: root)
        #expect(store.presentedError?.contains("暂停写入") == true)
        store.removeProject(UUID())
        #expect(try Data(contentsOf: index) == broken)
    }

    @Test("位于末尾的当前照片仍能组成完整比较组")
    @MainActor
    func comparisonAtEndIncludesPreviousPhotos() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CameraCullCompare-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let groups = (1...4).map { index in
            PhotoGroup(
                id: "\(index)",
                baseName: "IMG_\(index)",
                jpegURL: URL(fileURLWithPath: "/tmp/IMG_\(index).JPG"),
                rawURL: nil,
                xmpURL: nil,
                captureDate: nil,
                pixelWidth: 1,
                pixelHeight: 1
            )
        }
        let legacy = CullSession(
            sourceURL: root,
            destinationURL: nil,
            projectName: "比较测试",
            groups: groups,
            selectedGroupID: "4",
            updatedAt: .now
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(legacy).write(to: root.appendingPathComponent("CurrentSession.json"), options: .atomic)

        let store = SessionStore(storageDirectory: root)
        #expect(store.comparisonGroups(limit: 2).map(\.id) == ["3", "4"])
        #expect(store.comparisonGroups(limit: 4).map(\.id) == ["1", "2", "3", "4"])
    }

    private func temporaryScanDirectory() throws -> URL {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("CameraCullScan-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        return root
    }

    private func makeScanSource(in root: URL, named name: String, photos: [String]) throws -> URL {
        let source = root.appendingPathComponent(name, isDirectory: true)
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: false)
        for photo in photos {
            try Data().write(to: source.appendingPathComponent("\(photo).JPG"))
        }
        return source
    }

    @MainActor
    private func waitForScan(_ store: SessionStore) async throws {
        let deadline = ContinuousClock.now + .seconds(5)
        while store.isIndexing, ContinuousClock.now < deadline {
            try await Task.sleep(for: .milliseconds(10))
        }
        try #require(!store.isIndexing)
    }
}
