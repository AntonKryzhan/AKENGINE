module ak.profile_export
import ak.profile
import ak.residency
import ak.ai_state

native {
    fn ak_prof_stream(p: &mut AkProfile, state: &AkResidency) -> Unit {
        if ak_prof_serial(&*p) == 0 { return; }
        let m: &mut AkPerfMemory = &mut p.current.memory;
        m.stream_sources = state.grid.stats.origins;
        m.shared_cells = state.grid.stats.shared;
        m.retained_cells = state.grid.stats.retained;
        let resources: AkResourceStats = state.stream.manager.stats;
        let staging: AkMemoryStats = state.stream.manager.memory.stats;
        m.resident = resources.bytes; m.limit = state.stream.budget.resident;
        m.staging = staging.current; m.arena = cast<U64>(state.scratch.peak);
        m.active = cast<U64>(resources.live); m.pending = cast<U64>(resources.pending);
        m.failures = staging.failures+state.stream.stats.failed;
        m.allocated = staging.allocated; m.freed = staging.freed;
        if resources.peak > p.peak.resident { p.peak.resident = resources.peak; }
        if staging.peak > p.peak.staging { p.peak.staging = staging.peak; }
    }

    fn ak_prof_lod_snapshot(world: &AkWorld) -> AkPerfSimLod {
        if world.sim_policy.mode == 0 { return zero<AkPerfSimLod>(); }
        let policy: AkSimPolicy = ak_sim_policy(world.sim_policy);
        let s: &AkSimStats = &world.schedule.stats;
        return AkPerfSimLod(cast<U64>(policy.mode),cast<U64>(policy.budget),cast<U64>(policy.delay),cast<U64>(policy.paths),world.schedule.tick,
            cast<U64>(s.near_),cast<U64>(s.medium),cast<U64>(s.distant),cast<U64>(s.background),cast<U64>(s.pinned),
            cast<U64>(s.due),cast<U64>(s.ran),cast<U64>(s.deferred),cast<U64>(s.forced),cast<U64>(s.spent),cast<U64>(s.over),
            cast<U64>(s.paths),cast<U64>(s.waiting),cast<U64>(s.tests),cast<U64>(s.oldest),
            world.schedule.executed,world.schedule.postponed,world.schedule.overruns,world.schedule.searches,world.schedule.stalls);
    }

    fn ak_prof_regions(p: &mut AkProfile, world: &AkWorld) -> Unit {
        if ak_prof_serial(&*p) == 0 { return; }
        let m: &mut AkPerfMemory = &mut p.current.memory;
        let stats: AkSimRegionStats = world.simulation.stats;
        m.sim_sources = stats.sources; m.awake = stats.active; m.dormant = stats.dormant;
        m.resumed = stats.woken; m.suspended = stats.suspended; m.region_tests = stats.tests;
        m.lod = ak_prof_lod_snapshot(world);
    }

    fn ak_prof_nav_snapshot(mesh: &AkNavMesh, q: &AkSearch) -> AkPerfNav {
        if mesh.side == 0 && mesh.routing.mode == 0 { return zero<AkPerfNav>(); }
        let t: AkNavTileStats = mesh.tile_stats;
        return AkPerfNav(cast<U64>(mesh.side),cast<U64>(t.resident),cast<U64>(t.queued),cast<U64>(t.dirty),
            cast<U64>(t.clipped),cast<U64>(t.seams),t.built,t.reused,t.evicted,t.invalidated,t.batches,
            t.parallel_,t.waits,t.repaths,t.samples,t.bytes,
            q.hpa.searches,q.hpa.expanded,q.hpa.builds,q.hpa.hits,q.hpa.refined,q.hpa.local_expanded,q.hpa.publications,
            q.flow.builds,q.flow.hits,q.flow.expanded,q.flow.bytes,q.flow.uses,q.flow.evicted,q.samples,
            q.flat,q.fallback,q.bridges,cast<U64>(mesh.routing.mode));
    }
    fn ak_prof_nav(p: &mut AkProfile, mesh: &AkNavMesh, q: &AkSearch) -> Unit {
        if ak_prof_serial(&*p) == 0 { return; }
        p.current.memory.navigation = ak_prof_nav_snapshot(mesh,q);
    }

    // Per-tick admissions and completed worker ranges are separate from
    // NavMesh builds. Preserve the sample when all agents are dormant.
    fn ak_prof_ai_snapshot(ai: &AkAiWorld) -> AkPerfAi {
        if len(&ai.minds) == 0 { return zero<AkPerfAi>(); }
        let s: &AkAiBatchStats = &ai.batch.stats;
        return AkPerfAi(cast<U64>(len(&ai.minds)),cast<U64>(s.jobs.lanes),cast<U64>(s.jobs.ranges),
            cast<U64>(s.jobs.items),cast<U64>(s.jobs.waves),cast<U64>(s.active),cast<U64>(s.decisions),
            cast<U64>(s.follows),cast<U64>(s.ordered),cast<U64>(s.motion),cast<U64>(s.messages),
            ai.batch.waves,ai.batch.evaluated,ai.batch.moved,ai.batch.ordered);
    }
    fn ak_prof_ai(p: &mut AkProfile, ai: &AkAiWorld) -> Unit {
        if ak_prof_serial(&*p) == 0 { return; }
        ak_prof_nav(p,&ai.mesh,&ai.search);
        p.current.memory.ai = ak_prof_ai_snapshot(ai);
    }

    // Physics queries can run without AI. Copy only scalar counters into
    // the ring, never the live trees or the agent cache.
    fn ak_prof_spatial_snapshot(physics: &AkPhysicsWorld, ai: &AkAiWorld) -> AkPerfSpatial {
        let s: &AkSightStats = &ai.vision.stats;
        return AkPerfSpatial(cast<U64>(len(&physics.query.tree.nodes)),physics.query.tree.builds,physics.query.tree.refits,
            cast<U64>(len(&ai.vision.tree.nodes)),ai.vision.tree.builds,s.checks,s.hits,s.invalid,s.rays,s.candidates,s.volumes,s.linear);
    }
    fn ak_prof_spatial_active(s: AkPerfSpatial) -> Bool {
        return s.nodes != 0 || s.builds != 0 || s.refits != 0 || s.sight_nodes != 0 || s.sight_builds != 0 || s.checks != 0;
    }
    fn ak_prof_spatial(p: &mut AkProfile, physics: &AkPhysicsWorld, ai: &AkAiWorld) -> Unit {
        if ak_prof_serial(&*p) == 0 { return; }
        p.current.memory.spatial = ak_prof_spatial_snapshot(physics,ai);
    }

    fn ak_prof_value(out: &mut Buffer<U8>, key: Utf8, value: U64) -> Unit {
        ak_text_append(out,utf8_bytes(key)); ak_text_unsigned(out,value);
    }
    fn ak_prof_field(out: &mut Buffer<U8>, name: Utf8, value: U64) -> Unit {
        push(out,U8(44)); ak_text_quoted(out,utf8_bytes(name)); push(out,U8(58)); ak_text_unsigned(out,value);
    }
    fn ak_prof_nav_metric(out: &mut Buffer<U8>, json: Bool, name: Utf8, value: U64) -> Unit {
        if json { ak_prof_field(out,name,value); return; }
        push(out,U8(32)); ak_text_append(out,utf8_bytes(name)); push(out,U8(61)); ak_text_unsigned(out,value);
    }
    fn ak_prof_ai_metrics(out: &mut Buffer<U8>, s: AkPerfAi, json: Bool) -> Unit {
        if s.agents == 0 { return; }
        ak_prof_nav_metric(out,json,"aiLanes",s.lanes);
        ak_prof_nav_metric(out,json,"aiRanges",s.ranges);
        ak_prof_nav_metric(out,json,"aiItems",s.items);
        ak_prof_nav_metric(out,json,"aiWaves",s.waves);
        ak_prof_nav_metric(out,json,"aiActive",s.active);
        ak_prof_nav_metric(out,json,"aiDecisions",s.decisions);
        ak_prof_nav_metric(out,json,"aiFollows",s.follows);
        ak_prof_nav_metric(out,json,"aiOrdered",s.ordered);
        ak_prof_nav_metric(out,json,"aiMotion",s.motion);
        ak_prof_nav_metric(out,json,"aiMessages",s.messages);
        ak_prof_nav_metric(out,json,"aiTotalWaves",s.total_waves);
        ak_prof_nav_metric(out,json,"aiTotalDecisions",s.total_decisions);
        ak_prof_nav_metric(out,json,"aiTotalMotion",s.total_motion);
        ak_prof_nav_metric(out,json,"aiTotalOrdered",s.total_ordered);
    }
    fn ak_prof_spatial_metrics(out: &mut Buffer<U8>, s: AkPerfSpatial, json: Bool) -> Unit {
        if !ak_prof_spatial_active(s) { return; }
        ak_prof_nav_metric(out,json,"queryNodes",s.nodes);
        ak_prof_nav_metric(out,json,"queryBuilds",s.builds);
        ak_prof_nav_metric(out,json,"queryRefits",s.refits);
        ak_prof_nav_metric(out,json,"sightNodes",s.sight_nodes);
        ak_prof_nav_metric(out,json,"sightBuilds",s.sight_builds);
        ak_prof_nav_metric(out,json,"sightChecks",s.checks);
        ak_prof_nav_metric(out,json,"sightHits",s.hits);
        ak_prof_nav_metric(out,json,"sightInvalid",s.invalid);
        ak_prof_nav_metric(out,json,"sightRays",s.rays);
        ak_prof_nav_metric(out,json,"sightCandidates",s.candidates);
        ak_prof_nav_metric(out,json,"sightVolumes",s.volumes);
        ak_prof_nav_metric(out,json,"sightLinear",s.linear);
    }
    fn ak_prof_lod_metrics(out: &mut Buffer<U8>, s: AkPerfSimLod, json: Bool) -> Unit {
        if s.mode == 0 { return; }
        ak_prof_nav_metric(out,json,"simLodMode",s.mode);
        ak_prof_nav_metric(out,json,"simLodBudget",s.budget);
        ak_prof_nav_metric(out,json,"simLodDelay",s.delay);
        ak_prof_nav_metric(out,json,"simLodPathBudget",s.path_budget);
        ak_prof_nav_metric(out,json,"simLodTick",s.tick);
        ak_prof_nav_metric(out,json,"simLodNear",s.near_);
        ak_prof_nav_metric(out,json,"simLodMedium",s.medium);
        ak_prof_nav_metric(out,json,"simLodDistant",s.distant);
        ak_prof_nav_metric(out,json,"simLodBackground",s.background);
        ak_prof_nav_metric(out,json,"simLodPinned",s.pinned);
        ak_prof_nav_metric(out,json,"simLodDue",s.due);
        ak_prof_nav_metric(out,json,"simLodRan",s.ran);
        ak_prof_nav_metric(out,json,"simLodDeferred",s.deferred);
        ak_prof_nav_metric(out,json,"simLodForced",s.forced);
        ak_prof_nav_metric(out,json,"simLodSpent",s.spent);
        ak_prof_nav_metric(out,json,"simLodOver",s.over);
        ak_prof_nav_metric(out,json,"simLodPaths",s.paths);
        ak_prof_nav_metric(out,json,"simLodWaiting",s.waiting);
        ak_prof_nav_metric(out,json,"simLodTests",s.tests);
        ak_prof_nav_metric(out,json,"simLodOldest",s.oldest);
        ak_prof_nav_metric(out,json,"simLodExecuted",s.executed);
        ak_prof_nav_metric(out,json,"simLodPostponed",s.postponed);
        ak_prof_nav_metric(out,json,"simLodOverruns",s.overruns);
        ak_prof_nav_metric(out,json,"simLodSearches",s.searches);
        ak_prof_nav_metric(out,json,"simLodStalls",s.stalls);
    }
    fn ak_prof_nav_metrics(out: &mut Buffer<U8>, n: AkPerfNav, json: Bool) -> Unit {
        if n.side == 0 && n.routing == 0 { return; }
        ak_prof_nav_metric(out,json,"navRouting",n.routing);
        ak_prof_nav_metric(out,json,"navFlat",n.flat);
        ak_prof_nav_metric(out,json,"navFallback",n.fallback);
        ak_prof_nav_metric(out,json,"navBridges",n.bridges);
        ak_prof_nav_metric(out,json,"hpaSearches",n.hpa_searches);
        ak_prof_nav_metric(out,json,"hpaExpanded",n.hpa_expanded);
        ak_prof_nav_metric(out,json,"hpaBuilds",n.hpa_builds);
        ak_prof_nav_metric(out,json,"hpaHits",n.hpa_hits);
        ak_prof_nav_metric(out,json,"hpaRefined",n.hpa_refined);
        ak_prof_nav_metric(out,json,"hpaLocalExpanded",n.hpa_local_expanded);
        ak_prof_nav_metric(out,json,"hpaPublications",n.hpa_publications);
        ak_prof_nav_metric(out,json,"flowBuilds",n.flow_builds);
        ak_prof_nav_metric(out,json,"flowHits",n.flow_hits);
        ak_prof_nav_metric(out,json,"flowExpanded",n.flow_expanded);
        ak_prof_nav_metric(out,json,"flowBytes",n.flow_bytes);
        ak_prof_nav_metric(out,json,"flowUses",n.flow_uses);
        ak_prof_nav_metric(out,json,"flowEvicted",n.flow_evicted);
        ak_prof_nav_metric(out,json,"flowSamples",n.flow_samples);
        if n.side == 0 { return; }
        ak_prof_nav_metric(out,json,"navSide",n.side);
        ak_prof_nav_metric(out,json,"navResident",n.resident);
        ak_prof_nav_metric(out,json,"navQueued",n.queued);
        ak_prof_nav_metric(out,json,"navDirty",n.dirty);
        ak_prof_nav_metric(out,json,"navClipped",n.clipped);
        ak_prof_nav_metric(out,json,"navSeams",n.seams);
        ak_prof_nav_metric(out,json,"navBuilt",n.built);
        ak_prof_nav_metric(out,json,"navReused",n.reused);
        ak_prof_nav_metric(out,json,"navEvicted",n.evicted);
        ak_prof_nav_metric(out,json,"navInvalidated",n.invalidated);
        ak_prof_nav_metric(out,json,"navBatches",n.batches);
        ak_prof_nav_metric(out,json,"navParallel",n.parallel_);
        ak_prof_nav_metric(out,json,"navWaits",n.waits);
        ak_prof_nav_metric(out,json,"navRepaths",n.repaths);
        ak_prof_nav_metric(out,json,"navSamples",n.samples);
        ak_prof_nav_metric(out,json,"navBytes",n.bytes);
    }
    fn ak_prof_string(out: &mut Buffer<U8>, name: Utf8, value: Utf8) -> Unit {
        push(out,U8(44)); ak_text_quoted(out,utf8_bytes(name)); push(out,U8(58)); ak_text_quoted(out,utf8_bytes(value));
    }
    fn ak_prof_time(out: &mut Buffer<U8>, ns: U64) -> Unit {
        ak_text_unsigned(out,ns/1000); push(out,U8(46));
        push(out,48+cast<U8>((ns/100)%10)); push(out,48+cast<U8>((ns/10)%10)); push(out,48+cast<U8>(ns%10));
    }
    fn ak_prof_label(out: &mut Buffer<U8>, ns: U64) -> Unit {
        ak_text_unsigned(out,ns/1000000); push(out,U8(46));
        push(out,48+cast<U8>((ns/100000)%10)); push(out,48+cast<U8>((ns/10000)%10));
    }
    fn ak_prof_memory_json(out: &mut Buffer<U8>, m: AkPerfMemory) -> Unit {
        ak_prof_field(out,"rss",m.process.rss); ak_prof_field(out,"rssPeak",m.process.peak);
        ak_prof_field(out,"privateCommit",m.process.private_); ak_prof_field(out,"resident",m.resident);
        ak_prof_field(out,"residentLimit",m.limit); ak_prof_field(out,"staging",m.staging); ak_prof_field(out,"arenaPeak",m.arena);
        if m.stream_sources != 0 || m.sim_sources != 0 {
            ak_prof_field(out,"streamSources",cast<U64>(m.stream_sources));
            ak_prof_field(out,"sharedCells",cast<U64>(m.shared_cells));
            ak_prof_field(out,"retainedCells",cast<U64>(m.retained_cells));
            ak_prof_field(out,"simulationSources",cast<U64>(m.sim_sources));
            ak_prof_field(out,"awake",cast<U64>(m.awake));
            ak_prof_field(out,"dormant",cast<U64>(m.dormant));
            ak_prof_field(out,"woken",cast<U64>(m.resumed));
            ak_prof_field(out,"suspended",cast<U64>(m.suspended));
            ak_prof_field(out,"regionTests",cast<U64>(m.region_tests));
        }
        ak_prof_lod_metrics(out,m.lod,true);
        ak_prof_nav_metrics(out,m.navigation,true);
        ak_prof_ai_metrics(out,m.ai,true);
        ak_prof_spatial_metrics(out,m.spatial,true);
        ak_prof_field(out,"live",m.active); ak_prof_field(out,"pending",m.pending); ak_prof_field(out,"failures",m.failures);
        ak_prof_field(out,"stagingAllocated",m.allocated); ak_prof_field(out,"stagingFreed",m.freed);
        ak_prof_field(out,"vkAllocated",m.vk); ak_prof_field(out,"vkDeviceLocal",m.local); ak_prof_field(out,"vkHostVisible",m.host);
        ak_prof_field(out,"vkImages",m.images); ak_prof_field(out,"vkBuffers",m.buffers); ak_prof_field(out,"vkBlocks",m.blocks);
        let mut lanes: USize = m.jobs.lanes;
        if lanes < m.ecs.lanes { lanes = m.ecs.lanes; }
        ak_prof_field(out,"workers",cast<U64>(lanes)); ak_prof_field(out,"renderJobs",cast<U64>(m.jobs.ranges));
        ak_prof_field(out,"renderItems",cast<U64>(m.jobs.items)); ak_prof_field(out,"renderWaves",cast<U64>(m.jobs.waves));
        ak_prof_field(out,"ecsJobs",cast<U64>(m.ecs.ranges)); ak_prof_field(out,"ecsItems",cast<U64>(m.ecs.items));
        ak_prof_field(out,"ecsChanges",cast<U64>(m.ecs.changes)); ak_prof_field(out,"ecsWaves",cast<U64>(m.ecs.waves));
        ak_prof_field(out,"framesInFlight",cast<U64>(m.slots)); ak_prof_field(out,"prepareAheadNs",m.prepared);
        let sun: AkPerfShadows = m.shadows;
        ak_prof_field(out,"shadowCapacity",cast<U64>(sun.capacity));
        ak_prof_field(out,"shadowRequested",cast<U64>(sun.pages));
        ak_prof_field(out,"shadowResident",cast<U64>(sun.selected));
        ak_prof_field(out,"shadowCacheHits",cast<U64>(sun.hits));
        ak_prof_field(out,"shadowRedrawn",cast<U64>(sun.dirty));
        ak_prof_field(out,"shadowFeedback",cast<U64>(sun.feedback));
        ak_prof_field(out,"shadowDraws",cast<U64>(sun.batches));
        ak_prof_field(out,"shadowInstances",cast<U64>(sun.instances));
        ak_prof_field(out,"shadowFlags",cast<U64>(sun.flags));
        ak_prof_field(out,"shadowBytes",sun.bytes);
        let lamps: AkPerfLighting = sun.lighting;
        if lamps.forward_plus { ak_prof_field(out,"forwardPlus",1); }
        else { ak_prof_field(out,"forwardPlus",0); }
        ak_prof_field(out,"localLights",cast<U64>(lamps.visible));
        ak_prof_field(out,"localCulled",cast<U64>(lamps.culled));
        ak_prof_field(out,"localShadowLights",cast<U64>(lamps.shadowed));
        ak_prof_field(out,"localFaces",cast<U64>(lamps.faces));
        ak_prof_field(out,"localFaceHits",cast<U64>(lamps.reused));
        ak_prof_field(out,"localShadowDraws",cast<U64>(lamps.draws));
        ak_prof_field(out,"lightClusters",cast<U64>(lamps.grid));
        ak_prof_field(out,"volumeSlices",cast<U64>(lamps.slices));
        ak_prof_field(out,"lightingBufferBytes",cast<U64>(lamps.bytes));
        ak_prof_field(out,"clusterLinks",cast<U64>(lamps.links));
        ak_prof_field(out,"clusterPeak",cast<U64>(lamps.maximum));
        if lamps.measured { ak_prof_field(out,"clusterMeasured",1); }
        else { ak_prof_field(out,"clusterMeasured",0); }
        let rt: AkPerfRays = lamps.rays;
        ak_prof_field(out,"rtRequested",cast<U64>(rt.requested));
        ak_prof_field(out,"rtMode",cast<U64>(rt.mode));
        ak_prof_field(out,"rtBlas",cast<U64>(rt.blas));
        ak_prof_field(out,"rtInstances",cast<U64>(rt.instances));
        ak_prof_field(out,"rtTriangles",cast<U64>(rt.triangles));
        ak_prof_field(out,"rtBuilds",cast<U64>(rt.builds));
        ak_prof_field(out,"rtRefits",cast<U64>(rt.refits));
        ak_prof_field(out,"rtTlas",cast<U64>(rt.tlas));
        ak_prof_field(out,"rtBytes",rt.bytes);
        ak_prof_field(out,"rtUploadBytes",rt.upload);
        ak_prof_field(out,"rtMeasuredBlas",cast<U64>(rt.measured_blas));
        ak_prof_field(out,"rtCompactedBlas",cast<U64>(rt.compact_blas));
        ak_prof_field(out,"rtCompactSavedBytes",rt.saved_blas);
        ak_prof_field(out,"rtRetiringBytes",rt.retiring);
        ak_prof_field(out,"rtGiWidth",cast<U64>(rt.gi.width));
        ak_prof_field(out,"rtGiHeight",cast<U64>(rt.gi.height));
        ak_prof_field(out,"rtGiRays",cast<U64>(rt.gi.samples));
        ak_prof_field(out,"rtGiHistory",cast<U64>(rt.gi.history));
        ak_prof_field(out,"rtGiLimit",cast<U64>(rt.gi.limit));
        ak_prof_field(out,"rtGiReset",cast<U64>(rt.gi.reset));
        ak_prof_field(out,"rtGiBytes",rt.gi.bytes);
        ak_prof_field(out,"restir",cast<U64>(rt.gi.restir));
        ak_prof_field(out,"svgfPasses",cast<U64>(rt.gi.passes));
        let gi: AkPerfProbes = lamps.probes;
        ak_prof_field(out,"probeMode",cast<U64>(gi.mode));
        ak_prof_field(out,"probeCount",cast<U64>(gi.count));
        ak_prof_field(out,"probeUpdates",cast<U64>(gi.updates));
        ak_prof_field(out,"probeRays",cast<U64>(gi.updates)*256);
        ak_prof_field(out,"probeHistory",cast<U64>(gi.history));
        ak_prof_field(out,"probeVoxels",cast<U64>(gi.voxels));
        ak_prof_field(out,"probeLights",cast<U64>(gi.lights));
        ak_prof_field(out,"probeBytes",gi.bytes);
        ak_prof_field(out,"probeUploadBytes",gi.uploaded);
        if gi.relight { ak_prof_field(out,"probeRelight",1); }
        else { ak_prof_field(out,"probeRelight",0); }
        if gi.filtered { ak_prof_field(out,"probeDenoise",1); }
        else { ak_prof_field(out,"probeDenoise",0); }
        let t: AkPerfTextures = m.textures;
        ak_prof_field(out,"vramHeapBytes",t.heap);
        ak_prof_field(out,"textureBudget",t.limit);
        ak_prof_field(out,"textureBytes",t.bytes);
        ak_prof_field(out,"textureReused",cast<U64>(t.reused_images));
        ak_prof_field(out,"textureCreated",cast<U64>(t.new_images));
        ak_prof_field(out,"textureSharedBytes",t.shared_bytes);
        ak_prof_field(out,"textureDescriptorWrites",cast<U64>(t.writes));
        ak_prof_field(out,"textureSourceBytes",t.source);
        ak_prof_field(out,"texturePageBytes",t.uploaded);
        ak_prof_field(out,"pageTableBytes",t.table);
        ak_prof_field(out,"virtualTextures",cast<U64>(t.virtual_count));
        ak_prof_field(out,"virtualPages",cast<U64>(t.pages));
        ak_prof_field(out,"pageCapacity",cast<U64>(t.capacity));
        ak_prof_field(out,"residentPages",cast<U64>(t.resident));
        ak_prof_field(out,"pageRequests",cast<U64>(t.requests));
        ak_prof_field(out,"pageHits",cast<U64>(t.hits));
        ak_prof_field(out,"pageMisses",cast<U64>(t.missed));
        ak_prof_field(out,"pageUploads",cast<U64>(t.streamed));
        ak_prof_field(out,"pageEvictions",cast<U64>(t.evictions));
        ak_prof_field(out,"pageBacklog",cast<U64>(t.queued));
        ak_prof_field(out,"mipBiasHalfSteps",cast<U64>(t.bias_half));
        ak_prof_field(out,"qualityStep",cast<U64>(t.quality));
        ak_prof_field(out,"qualityTargetNs",t.target_ns);
        ak_prof_field(out,"qualityAverageNs",t.average);
        let v: AkPerfVisibility = m.visibility;
        ak_prof_field(out,"visibilityPath",cast<U64>(v.path)); ak_prof_field(out,"readbackBytes",v.readback_bytes);
        ak_prof_field(out,"vkDeviceType",cast<U64>(v.device_type)); ak_prof_field(out,"vkVendorId",cast<U64>(v.vendor_id));
        ak_prof_field(out,"vkDeviceId",cast<U64>(v.device_id)); ak_prof_field(out,"vkDriverVersion",cast<U64>(v.driver_version));
        ak_prof_field(out,"gpuInstances",cast<U64>(v.instances)); ak_prof_field(out,"hiZOccluders",cast<U64>(v.seeds));
        ak_prof_field(out,"meshletCommands",cast<U64>(v.clusters)); ak_prof_field(out,"indirectCommands",cast<U64>(v.indirect));
        ak_prof_field(out,"indirectCalls",cast<U64>(v.calls));
        ak_prof_field(out,"waveVisibility",cast<U64>(v.wave));
        ak_prof_field(out,"countedCalls",cast<U64>(v.counted_calls));
        ak_prof_field(out,"countedSlots",cast<U64>(v.counted_slots));
        ak_prof_field(out,"meshGrassRuns",cast<U64>(v.mesh_runs));
        ak_prof_field(out,"emitJobs",cast<U64>(v.emit_jobs));
        ak_prof_field(out,"emitGroups",cast<U64>(v.emit_groups));
        ak_prof_field(out,"packWorkerLanes",cast<U64>(v.pack_lanes));
        ak_prof_field(out,"packetSavedBytes",v.packet_saved);
        ak_prof_field(out,"instanceSavedBytes",v.instance_saved);
        ak_prof_field(out,"descriptorSavedBytes",v.descriptor_saved);
        ak_prof_field(out,"hostPacketReusedBytes",v.host_reused);
        ak_prof_field(out,"terrainPatches",cast<U64>(v.patches));
        if v.measured {
            ak_prof_field(out,"terrainLod0",cast<U64>(v.terrain[0])); ak_prof_field(out,"terrainLod1",cast<U64>(v.terrain[1]));
            ak_prof_field(out,"terrainLod2",cast<U64>(v.terrain[2])); ak_prof_field(out,"terrainLod3",cast<U64>(v.terrain[3]));
            ak_prof_field(out,"terrainLod4",cast<U64>(v.terrain[4])); ak_prof_field(out,"terrainLod5",cast<U64>(v.terrain[5]));
            ak_prof_field(out,"terrainCulled",cast<U64>(v.terrain[6])); ak_prof_field(out,"terrainTriangles",cast<U64>(v.terrain[7]));
            ak_prof_field(out,"lod0",cast<U64>(v.counts[0])); ak_prof_field(out,"lod1",cast<U64>(v.counts[1]));
            ak_prof_field(out,"lod2",cast<U64>(v.counts[2])); ak_prof_field(out,"frustumRejected",cast<U64>(v.counts[3]));
            ak_prof_field(out,"occluded",cast<U64>(v.counts[4])); ak_prof_field(out,"meshletsTested",cast<U64>(v.counts[8]));
            ak_prof_field(out,"meshletsRejected",cast<U64>(v.counts[9])); ak_prof_field(out,"nonemptyDraws",cast<U64>(v.counts[10]));
            ak_prof_field(out,"visibleTriangles",cast<U64>(v.counts[11]));
        }
        ak_prof_field(out,"upload",m.upload); ak_prof_field(out,"vertices",m.vertices);
        ak_prof_field(out,"batches",m.batches); ak_prof_field(out,"triangles",m.triangles);
    }

    fn ak_prof_groups(out: &mut Buffer<U8>, device: Bool, times: Slice<U64>) -> Unit {
        push(out,U8(123));
        for i in 0..len(times) {
            if i != 0 { push(out,U8(44)); }
            ak_text_quoted(out,utf8_bytes(ak_prof_name(device,i))); push(out,U8(58)); ak_text_unsigned(out,times[i]);
        }
        push(out,U8(125));
    }
    fn ak_prof_state(status: I32) -> Utf8 {
        if status == 0 { return "off"; }
        if status == 1 { return "unsupported"; }
        if status == 2 { return "pending"; }
        if status == 3 { return "measured"; }
        return "error";
    }

    fn ak_prof_prep_event(out: &mut Buffer<U8>, title: Utf8, serial: U64, origin: U64,
        first: U64, last: U64, thread: U64) -> Unit {
        if first < origin || last <= first { return; }
        ak_prof_value(out,",{\"ph\":\"X\",\"pid\":1,\"tid\":",thread);
        if thread == 1 { ak_prof_string(out,"cat","Scene preparation"); }
        else { ak_prof_string(out,"cat","AKARI worker"); }
        ak_prof_string(out,"name",title);
        ak_text_append(out,utf8_bytes(",\"ts\":")); ak_prof_time(out,first-origin);
        ak_text_append(out,utf8_bytes(",\"dur\":")); ak_prof_time(out,last-first);
        ak_prof_value(out,",\"args\":{\"sample\":",serial);
        ak_text_append(out,utf8_bytes("}}"));
    }

    fn ak_prof_prep_json(out: &mut Buffer<U8>, p: &AkPerfPrep) -> Unit {
        ak_prof_value(out,",\"scenePreparation\":{\"view\":",cast<U64>(p.view));
        ak_prof_field(out,"selected",cast<U64>(p.selection));
        if p.play { ak_prof_field(out,"play",1); } else { ak_prof_field(out,"play",0); }
        ak_prof_string(out,"akari",ak_prep_action(p.action));
        ak_prof_field(out,"terrainEpoch",p.terrain_epoch);
        ak_prof_field(out,"opaqueLandDraws",cast<U64>(p.land_draws));
        if p.vk_frame_ns != 0 || p.vk_post_ns != 0 || p.vk_material_ns != 0 {
            ak_prof_field(out,"vkFrameNs",p.vk_frame_ns);
            ak_prof_field(out,"vkPostNs",p.vk_post_ns);
            ak_prof_field(out,"vkMaterialNs",p.vk_material_ns);
            if p.vk_built { ak_prof_field(out,"vkFrameBuilt",1); } else { ak_prof_field(out,"vkFrameBuilt",0); }
            if p.vk_generation { ak_prof_field(out,"vkGenerationChanged",1); } else { ak_prof_field(out,"vkGenerationChanged",0); }
            if p.vk_sets { ak_prof_field(out,"vkSetCountChanged",1); } else { ak_prof_field(out,"vkSetCountChanged",0); }
        }
        ak_prof_field(out,"grid",cast<U64>(p.grid));
        ak_prof_field(out,"voxels",cast<U64>(p.voxels));
        ak_prof_field(out,"workerNs",saturating_sub(p.worker.finish,p.worker.start));
        if p.probe_build { ak_prof_field(out,"probeBuild",1); } else { ak_prof_field(out,"probeBuild",0); }
        if p.scroll { ak_prof_field(out,"probeScroll",1); } else { ak_prof_field(out,"probeScroll",0); }
        ak_text_append(out,utf8_bytes(",\"ns\":{"));
        for k in 0..16 {
            if k != 0 { push(out,U8(44)); }
            ak_text_quoted(out,utf8_bytes(ak_prep_name(k))); push(out,U8(58)); ak_text_unsigned(out,p.ns[k]);
        }
        ak_text_append(out,utf8_bytes("}}"));
    }

    fn ak_prof_earlier_prep(p: &AkProfile) -> Buffer<AkPerfSpan> {
        let mut earlier: Buffer<AkPerfSpan> = buffer<AkPerfSpan>(0);
        let dropped: U64 = saturating_sub(p.written,cast<U64>(len(&p.spans)));
        if dropped != 0 {
            for i in 0..len(&p.samples) {
                let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
                for j in 0..2 {
                    if s.parent_ids[j] != 0 && s.parent_ids[j] <= dropped { push(&mut earlier,s.parents[j]); }
                }
            }
        }
        return move earlier;
    }

    fn ak_prof_json(p: &AkProfile) -> Buffer<U8> {
        let r: AkPerfSummary = ak_prof_summary(p);
        let mut out: Buffer<U8> = ak_text_copy(utf8_bytes("{\"displayTimeUnit\":\"ms\",\"traceEvents\":["));
        let earlier: Buffer<AkPerfSpan> = ak_prof_earlier_prep(p);
        for i in 0..len(&earlier)+len(&p.spans) {
            let mut item: AkPerfSpan = zero<AkPerfSpan>();
            if i < len(&earlier) { item = earlier[i]; }
            else {
                let at: USize = (cast<USize>(p.written%8192)+8192-len(&p.spans)+(i-len(&earlier)))%8192;
                item = p.spans[at];
            }
            if i != 0 { push(&mut out,U8(44)); }
            ak_text_append(&mut out,utf8_bytes("{\"ph\":\"X\",\"pid\":1,\"tid\":"));
            if item.gpu { ak_text_append(&mut out,utf8_bytes("2,\"cat\":\"GPU\"")); }
            else if item.group >= 16 { ak_text_append(&mut out,utf8_bytes("4,\"cat\":\"Frame pacing\"")); }
            else { ak_text_append(&mut out,utf8_bytes("1,\"cat\":\"CPU\"")); }
            ak_prof_string(&mut out,"name",ak_prof_name(item.gpu,item.group));
            ak_text_append(&mut out,utf8_bytes(",\"ts\":")); ak_prof_time(&mut out,item.start-p.origin);
            ak_text_append(&mut out,utf8_bytes(",\"dur\":")); ak_prof_time(&mut out,item.ns);
            ak_prof_value(&mut out,",\"args\":{\"sample\":",item.serial);
            ak_text_append(&mut out,utf8_bytes("}}"));
            // Group 5 can contain two disjoint intervals. Match both the ring
            // generation and the containing parent, including after wrap.
            if !item.gpu && item.group == 5 && item.serial != 0 {
                let slot: USize = cast<USize>((item.serial-1)%240);
                if slot < len(&p.samples) && p.samples[slot].serial == item.serial {
                    let prep: &AkPerfPrep = &p.samples[slot].prep;
                    for k in 0..16 {
                        let start: U64 = prep.starts[k];
                        let end: U64 = saturating_add(start,prep.ns[k]);
                        if start >= item.start && end <= saturating_add(item.start,item.ns) {
                            ak_prof_prep_event(&mut out,ak_prep_name(k),item.serial,p.origin,start,end,1);
                        }
                    }
                }
            }
        }
        for i in 0..len(&p.samples) {
            let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
            if i != 0 || len(&p.spans) != 0 { push(&mut out,U8(44)); }
            ak_text_append(&mut out,utf8_bytes("{\"ph\":\"C\",\"name\":\"Memory (bytes)\",\"pid\":1,\"tid\":1,\"ts\":"));
            ak_prof_time(&mut out,s.stamp-p.origin);
            ak_prof_value(&mut out,",\"args\":{\"RSS\":",s.memory.process.rss);
            ak_prof_field(&mut out,"Stream",s.memory.resident); ak_prof_field(&mut out,"Staging",s.memory.staging);
            ak_prof_field(&mut out,"Vulkan",s.memory.vk);
            ak_text_append(&mut out,utf8_bytes("}}"));
            let w: AkPrepWorker = s.prep.worker;
            if w.finish > w.start {
                ak_prof_prep_event(&mut out,ak_prep_name(7),s.serial,p.origin,w.start,w.geometry,3);
                ak_prof_prep_event(&mut out,ak_prep_name(8),s.serial,p.origin,w.geometry,w.direct,3);
                ak_prof_prep_event(&mut out,ak_prep_name(9),s.serial,p.origin,w.direct,w.links,3);
                ak_prof_prep_event(&mut out,ak_prep_name(10),s.serial,p.origin,w.links,w.finish,3);
            }
        }
        ak_text_append(&mut out,utf8_bytes("],\"akProfile\":{\"version\":1,\"gpuClock\":\"relative to CPU submit\",\"summary\":{\"samples\":"));
        ak_text_unsigned(&mut out,p.total); ak_prof_field(&mut out,"frames",p.frames); ak_prof_field(&mut out,"ticks",p.ticks);
        ak_prof_field(&mut out,"budgetNs",p.budget); ak_prof_field(&mut out,"overBudget",p.slow);
        ak_prof_field(&mut out,"overwrittenSpans",saturating_sub(p.written,8192));
        ak_prof_field(&mut out,"window",cast<U64>(r.count)); ak_prof_field(&mut out,"gpuSamples",p.gpu_frames);
        ak_prof_field(&mut out,"gpuMissed",p.missed); ak_prof_string(&mut out,"gpuStatus",ak_prof_state(p.last_gpu));
        ak_prof_field(&mut out,"cpuP50Ns",r.p50); ak_prof_field(&mut out,"cpuP95Ns",r.p95); ak_prof_field(&mut out,"cpuP99Ns",r.p99);
        ak_prof_field(&mut out,"cpuMaxNs",r.peak); ak_prof_field(&mut out,"worstCpuSample",r.worst);
        ak_prof_field(&mut out,"gpuP50Ns",r.gpu50); ak_prof_field(&mut out,"gpuP95Ns",r.gpu95); ak_prof_field(&mut out,"gpuP99Ns",r.gpu99);
        ak_prof_field(&mut out,"gpuMaxNs",r.gpu_peak); ak_prof_field(&mut out,"worstGpuSample",r.gpu_worst);
        ak_prof_string(&mut out,"bottleneck",ak_prof_reason(r.bound));
        if p.frames > 1 {
            let warm: AkPerfSummary = ak_prof_window(p,true);
            if warm.count != 0 {
                ak_prof_field(&mut out,"warmFrames",cast<U64>(warm.count));
                ak_prof_field(&mut out,"warmCpuP95Ns",warm.p95);
                if warm.devices != 0 { ak_prof_field(&mut out,"warmGpuP95Ns",warm.gpu95); }
                ak_prof_string(&mut out,"warmBottleneck",ak_prof_reason(warm.bound));
                ak_prof_string(&mut out,"warmCpuHotspot",ak_prof_name(false,warm.hot_cpu));
                if warm.devices != 0 { ak_prof_string(&mut out,"warmGpuHotspot",ak_prof_name(true,warm.hot_gpu)); }
            }
        }
        if r.count != 0 { ak_prof_string(&mut out,"cpuHotspot",ak_prof_name(false,r.hot_cpu)); }
        if r.devices != 0 { ak_prof_string(&mut out,"gpuHotspot",ak_prof_name(true,r.hot_gpu)); }
        ak_prof_field(&mut out,"rssPeak",p.peak.process.peak); ak_prof_field(&mut out,"rssGrowth",r.growth);
        ak_prof_field(&mut out,"rssConsecutiveIncreases",cast<U64>(r.rss_rises));
        ak_prof_field(&mut out,"vkPeak",p.peak.vk); ak_prof_field(&mut out,"residentPeak",p.peak.resident);
        ak_prof_field(&mut out,"stagingPeak",p.peak.staging); ak_prof_field(&mut out,"arenaPeak",p.peak.arena);
        ak_prof_field(&mut out,"failures",p.peak.failures);
        if r.pressure { ak_text_append(&mut out,utf8_bytes(",\"memoryPressure\":true")); }
        else { ak_text_append(&mut out,utf8_bytes(",\"memoryPressure\":false")); }
        ak_text_append(&mut out,utf8_bytes("},\"samples\":["));
        for i in 0..len(&p.samples) {
            let s: &AkPerfSample = &p.samples[ak_prof_at(p,i)];
            if i != 0 { push(&mut out,U8(44)); }
            ak_prof_value(&mut out,"{\"id\":",s.serial);
            if s.kind == 0 { ak_prof_string(&mut out,"kind","tick"); }
            else if s.kind == 1 { ak_prof_string(&mut out,"kind","frame"); }
            else if s.kind == 3 { ak_prof_string(&mut out,"kind","load"); }
            else { ak_prof_string(&mut out,"kind","editor"); }
            ak_prof_field(&mut out,"endNs",s.stamp-p.origin); ak_prof_field(&mut out,"cpuNs",s.work);
            ak_prof_field(&mut out,"presentFpsTenths",s.fps10);
            ak_prof_field(&mut out,"presentIntervalNs",s.present_ns);
            ak_prof_field(&mut out,"fenceWaitNs",s.pacing[0]);
            ak_prof_field(&mut out,"frameLimiterWaitNs",s.pacing[1]);
            ak_prof_field(&mut out,"eventWaitNs",s.pacing[2]);
            ak_prof_field(&mut out,"acquireNs",s.pacing[3]);
            ak_prof_field(&mut out,"queuePresentNs",s.pacing[4]);
            ak_prof_field(&mut out,"acquireRetries",s.acquire_retries);
            ak_prof_field(&mut out,"targetPeriodNs",s.limit_ns);
            ak_prof_field(&mut out,"presentP95Ns",s.present95);
            ak_prof_string(&mut out,"gpuStatus",ak_prof_state(s.status));
            if s.status == 3 { ak_prof_field(&mut out,"gpuNs",s.device); }
            else { ak_text_append(&mut out,utf8_bytes(",\"gpuNs\":null")); }
            ak_text_append(&mut out,utf8_bytes(",\"cpu\":")); ak_prof_groups(&mut out,false,slice(&s.cpu,0,16));
            ak_text_append(&mut out,utf8_bytes(",\"gpu\":")); ak_prof_groups(&mut out,true,slice(&s.gpu,0,32));
            ak_prof_prep_json(&mut out,&s.prep);
            ak_prof_memory_json(&mut out,s.memory);
            push(&mut out,U8(125));
        }
        ak_text_append(&mut out,utf8_bytes("]}}\n"));
        return move out;
    }

    fn ak_prof_save(p: &AkProfile, path: Slice<U8>) -> Bool {
        if len(path) == 0 { return true; }
        if !ak_asset_has_extension(path,utf8_bytes(".json")) { return false; }
        let content: Buffer<U8> = ak_prof_json(p);
        let status: I32 = os_file_write_atomic(path,slice(&content,0,len(&content)));
        if status != 0 { os_console(utf8_bytes("Cannot write profile trace\n"),true); return false; }
        let r: AkPerfSummary = ak_prof_summary(p);
        let mut message: Buffer<U8> = ak_text_copy(utf8_bytes("Profile"));
        ak_prof_value(&mut message," samples=",p.total); ak_prof_value(&mut message," cpuP95Ns=",r.p95);
        ak_text_append(&mut message,utf8_bytes(" gpu=")); ak_text_append(&mut message,utf8_bytes(ak_prof_state(p.last_gpu)));
        if r.devices != 0 { ak_prof_value(&mut message," gpuP95Ns=",r.gpu95); }
        ak_prof_value(&mut message," rssPeak=",p.peak.process.peak); ak_prof_value(&mut message," vkPeak=",p.peak.vk);
        ak_text_append(&mut message,utf8_bytes(" limit=")); ak_text_append(&mut message,utf8_bytes(ak_prof_reason(r.bound)));
        push(&mut message,U8(10)); os_console(slice(&message,0,len(&message)),false);
        return true;
    }
}
