import Foundation

/// The one way to change the path geometry of a layer and, where it belongs to a path
/// group, of every other member: anchors with their grips, their count and order, the
/// open or closed state and the movement rectangle. Each member keeps its direction,
/// enablement, perspective, depth and every other setting. Places given in percent of
/// the path length (depth changes, the place of an attached symbol) move by one shared
/// map where the caller passes one, as for extensions and uneven stretching.
///
/// Building and validating the candidate is independent of installing it and of Undo, so
/// committed changes and canvas drafts can use the same function.
struct WSSPathGeometryRejection: Error {
    enum Cause: Equatable {
        /// The edited layer has no path data to change.
        case missingPath
        /// The new geometry itself: its preparation reason where it is one of the path
        /// rejections (sampling, complexity, region, anchors too close).
        case geometry(WSSPathRejection.Reason?)
        /// A closed path in a group with Slime members; `layers` are the Slime members.
        case closedWithSlime
        /// A rule of one member's effect, such as the Slime emission interval for the
        /// longer path; `layers` holds exactly that member.
        case effect
        /// A limit the scene shares, checked over all layers. No member is named as its
        /// sole cause: `layers` is empty, `members` lists the changed layers.
        case scene
    }

    let cause: Cause
    /// Model indices of the layers the cause can be attributed to, possibly none.
    let layers: [Int]
    /// Model indices of every layer the change would have written, in model order.
    let members: [Int]
    /// The error the check raised, as validation reports it.
    let underlying: Error
}

extension WSSSceneDocumentV1 {
    /// The layers a geometry change of the layer at `index` writes: the members of its
    /// path group in model order, or the layer alone.
    func pathGroupMembers(of index: Int) -> [Int] {
        guard let id = layers[index].pathLink else { return [index] }
        return layers.indices.filter { layers[$0].pathLink == id }
    }

    /// A complete, validated model with `geometry` in the layer at `index` and in all
    /// members of its path group. `places` maps every member's own percentages of path
    /// length. Throws `WSSPathGeometryRejection`; this model is never changed.
    func replacingPathGeometry(
        at index: Int, with geometry: WSSPathLink.Geometry,
        places: ((Float) -> Float)? = nil
    ) throws -> Self {
        let members = pathGroupMembers(of: index)
        func reject(_ cause: WSSPathGeometryRejection.Cause, _ layers: [Int], _ error: Error)
            -> WSSPathGeometryRejection
        {
            .init(cause: cause, layers: layers, members: members, underlying: error)
        }
        guard layers[index].content.linkableGeometry != nil else {
            throw reject(.missingPath, [index], WSSSceneError.invalid("path missing"))
        }
        // The shared geometry once, for every member alike. Members take this value with
        // their own direction and enablement, so their copies share one preparation.
        var shared = WSSMusicNotesPath(
            enabled: true, closed: geometry.closed, direction: .forward,
            anchors: geometry.anchors)
        do {
            _ = try shared.prepare(in: geometry.region)
        } catch {
            var reason: WSSPathRejection.Reason?
            if case WSSSceneError.invalid(let detail) = error {
                reason = WSSPathRejection.reason(ofDetail: detail)
            }
            throw reject(.geometry(reason), members, error)
        }
        let slime = members.filter { layers[$0].content.isSlime }
        if geometry.closed, !slime.isEmpty {
            throw reject(
                .closedWithSlime, slime,
                WSSSceneError.invalid("path link closed path with slime"))
        }
        var candidate = self
        for member in members {
            let content = layers[member].content
            guard let own = content.storedPath else {
                // A member without a path breaks the group already; validation says so.
                throw reject(.missingPath, [member], WSSSceneError.invalid("path missing"))
            }
            shared.direction = own.direction
            shared.enabled = own.enabled
            var changed = content.withPathGeometry(shared, region: geometry.region)
            if let places { changed = changed.movingPathPlaces(places) }
            do {
                try changed.validatePathMember()
            } catch {
                throw reject(.effect, [member], error)
            }
            candidate.layers[member].content = changed
        }
        do {
            _ = try candidate.explainingLimits { try candidate.scene() }
        } catch {
            throw reject(.scene, [], error)
        }
        return candidate
    }
}

extension WSSSceneDocumentV1.Layer.Content {
    /// The stored path of a Music Notes, Slime or Bézier Particles layer, also where it
    /// is inactive (Linear notes, Slime in a falling mode), or of text along its path.
    var storedPath: WSSMusicNotesPath? {
        switch self {
        case .musicNotes(let notes): return notes.path
        case .text(let text): return text.motion.arrangement == .path ? text.path : nil
        case .slime(let slime): return slime.path
        case .particles(let particles):
            guard case .bezier(_, let path) = particles.source else { return nil }
            return path
        default: return nil
        }
    }

    /// The layer with this path and movement rectangle, every other value unchanged.
    /// Writes inactive paths too; checks nothing.
    func withPathGeometry(_ path: WSSMusicNotesPath, region: WSSSceneDocumentV1.Region) -> Self {
        switch self {
        case .musicNotes(var notes):
            notes.path = path
            notes.region = region
            return .musicNotes(notes)
        case .text(var text):
            guard text.motion.arrangement == .path else { return self }
            text.path = path
            text.region = region
            return .text(text)
        case .slime(var slime):
            slime.path = path
            slime.flowRegion = region
            return .slime(slime)
        case .particles(var particles):
            guard case .bezier = particles.source else { return self }
            particles.source = .bezier(region: region, path: path)
            return .particles(particles)
        default: return self
        }
    }

    /// Depth change points and the place of an attached symbol or text, moved by `map`. The
    /// same rule as for a stretched or extended path of a single layer.
    func movingPathPlaces(_ map: (Float) -> Float) -> Self {
        switch self {
        case .musicNotes(var notes):
            notes.depth = notes.depth?.moved(map)
            if notes.anchorPosition != nil || notes.placementMode == .anchoredSingle {
                notes.anchorPosition = map(notes.anchorPosition ?? 50)
            }
            return .musicNotes(notes)
        case .text(var text):
            text.motion.position = map(text.motion.position)
            return .text(text)
        case .slime(var slime):
            slime.depth = slime.depth?.moved(map)
            return .slime(slime)
        case .particles(var particles):
            particles.depth = particles.depth?.moved(map)
            return .particles(particles)
        default: return self
        }
    }

    /// The checks of one layer alone, so that a failure names this member. Limits the
    /// scene shares are left to the scene check.
    func validatePathMember() throws {
        switch self {
        case .musicNotes(let notes): try notes.validate()
        case .text(let text): try text.validate()
        case .particles(let particles): try particles.validate()
        case .slime(let slime):
            try slime.configuration.validate()
            let transform = try slime.nativeTransform()
            try slime.validateFlowGeometry()
            _ = try slime.flowCapacity()
            _ = try slime.fallingCapacity(transform: transform)
        default: break
        }
    }
}

extension WSSEditorDocument {
    /// The validated working model with new path geometry for the layer and its group,
    /// without installing it or registering Undo. For committed changes and drafts.
    func pathGeometryCandidate(
        layer id: WSSLayerID, geometry: WSSPathLink.Geometry,
        places: ((Float) -> Float)? = nil
    ) throws -> WSSSceneDocumentV1 {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }) else {
            throw WSSSceneError.invalid("path layer missing")
        }
        return try state.workingModel.replacingPathGeometry(
            at: index, with: geometry, places: places)
    }

    /// Writes new path geometry to the layer and every member of its group as one Undo
    /// step. A rejection installs nothing and registers no Undo.
    func changePathGeometry(
        layer id: WSSLayerID, geometry: WSSPathLink.Geometry,
        places: ((Float) -> Float)? = nil, name: String
    ) throws {
        guard permitsStructureEditing, finishEditing() else { return }
        let candidate = try pathGeometryCandidate(layer: id, geometry: geometry, places: places)
        try mutate(candidate, name: name)
    }

    /// The editor IDs of model indices from a rejection, for messages naming layers.
    func layerIDs(_ indices: [Int]) -> [WSSLayerID] {
        indices.compactMap { identity.layers.indices.contains($0) ? identity.layers[$0].id : nil }
    }
}

// MARK: - Path tools

/// A refused change of a linked path, worded for the editor. It names a layer only
/// where the cause belongs to that layer alone.
struct WSSPathGroupRefusal: LocalizedError {
    let rejection: WSSPathGeometryRejection
    let context: WSSPathRejection.Context
    /// Layer list names of `rejection.layers`, in the same order.
    let names: [String]
    /// A refused link: no group existed yet, so the closing sentence says that no link
    /// was made instead of naming linked paths.
    var linking = false

    var errorDescription: String? { localized() }

    func localized(language: String? = nil) -> String {
        func text(_ key: String) -> String {
            let full = "editor.path.group." + key
            if let language { return Localization.string(key: full, language: language) }
            return Localization.string(key: full)
        }
        func format(_ key: String, _ arguments: [CVarArg]) -> String {
            String(
                format: text(key), locale: language.map(Locale.init(identifier:)) ?? .current,
                arguments: arguments)
        }
        // The cause and the outcome first, the technical details of the cause last.
        func withDetail(_ message: String, _ detail: String?) -> String {
            guard let detail else { return message }
            return EditorText.errorWithDetail.format(message, detail, language: language)
        }
        let underlying = EditorErrorPresentation.parts(rejection.underlying, language: language)
        let cause: String
        switch rejection.cause {
        case .geometry(let reason?):
            guard case WSSSceneError.invalid(let detail) = rejection.underlying else {
                cause = format("invalid", [underlying.explanation])
                break
            }
            // The wording of a single path, for the shape all members share.
            let single = WSSPathRejection(reason: reason, context: context, detail: detail)
                .localized(language: language)
            return withDetail(single + " " + text("shared"), detail)
        case .geometry(nil), .missingPath:
            cause = format("invalid", [underlying.explanation])
        case .closedWithSlime:
            cause = format("closedWithSlime", [names.joined(separator: ", ")])
        case .effect:
            cause = format("member", [names.first ?? "", underlying.explanation])
        case .scene:
            cause = format("scene", [underlying.explanation])
        }
        let detail = rejection.cause == .closedWithSlime ? nil : underlying.detail
        let outcome = linking ? "keep.link" : "keep." + context.rawValue
        return withDetail(cause + " " + text(outcome), detail)
    }
}

extension WSSEditorDocument {
    /// Model indices of the other members of the layer's path group, nil without one.
    func pathGroup(of id: WSSLayerID) -> [Int]? {
        guard let index = identity.layers.firstIndex(where: { $0.id == id }),
            state.workingModel.layers[index].pathLink != nil
        else { return nil }
        return state.workingModel.pathGroupMembers(of: index)
    }

    /// Whether the layer may get a closed path: the layer itself allows one and no
    /// member of its path group is Slime.
    func pathAllowsClosing(_ id: WSSLayerID) -> Bool {
        guard let layer = pathLayer(id), layer.allowsClosedPath else { return false }
        guard let members = pathGroup(of: id) else { return true }
        return !members.contains { state.workingModel.layers[$0].content.isSlime }
    }

    /// The templates the path menu offers: the layer's own, without closed shapes
    /// where its path group does not allow them.
    func pathTemplates(_ id: WSSLayerID) -> [WSSMusicNotesPath.EditorTemplate] {
        guard let layer = pathLayer(id) else { return [] }
        let closing = pathAllowsClosing(id)
        return layer.pathTemplates.filter {
            closing || !$0.makePath(direction: .forward).closed
        }
    }

    /// For a path tool: the working model with `content` as the layer at `index` and
    /// its new path geometry carried to every member of the path group, validated as a
    /// whole. `places` moves the percentages of every member, the edited one included,
    /// so `content` carries them unmoved. Nil where the layer has no path group or its
    /// geometry is unchanged: then the tool's own single-layer handling applies.
    /// `base` replaces the working model, for canvas gestures that compute every draft
    /// from the model they began with. Throws `WSSPathGroupRefusal`.
    func linkedPathModel(
        at index: Int, content: WSSSceneDocumentV1.Layer.Content,
        places: ((Float) -> Float)? = nil, context: WSSPathRejection.Context,
        base: WSSSceneDocumentV1? = nil
    ) throws -> WSSSceneDocumentV1? {
        var model = base ?? state.workingModel
        guard model.layers.indices.contains(index), model.layers[index].pathLink != nil,
            let geometry = content.linkableGeometry,
            geometry != model.layers[index].content.linkableGeometry
        else { return nil }
        model.layers[index].content = content
        do {
            return try model.replacingPathGeometry(at: index, with: geometry, places: places)
        } catch let rejection as WSSPathGeometryRejection {
            throw WSSPathGroupRefusal(
                rejection: rejection, context: context,
                names: rejection.layers.map { layerDisplayName(at: $0) })
        }
    }
}
