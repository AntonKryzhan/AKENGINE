module ak.editor.asset_jobs
import ak.editor.startup

native {
    // The resource owns a single stable allocation until poll/join. Jobs have
    // private paths, readers and decoders, never a pointer into the live editor.
    fn ak_cards_run(work: &mut AkCardBatch) -> Unit {
        for i in 0..len(&work.tickets) {
            let item: &mut AkCardTicket = &mut work.tickets[i];
            if item.job.inventory { ak_card_package(&item.job,&mut item.result); }
            else { ak_card_inspect(&item.job,&mut item.result); }
            item.complete = true;
        }
    }

    unsafe fn ak_cards_windows(user: OpaqueHandle) -> U32 {
        let work: Ptr<AkCardBatch> = handle_ptr<AkCardBatch>(user);
        ak_cards_run(&mut *work);
        return 0;
    }

    unsafe fn ak_cards_linux(user: OpaqueHandle) -> OpaqueHandle {
        ak_cards_windows(user);
        return ak_vk_null();
    }

    fn ak_cards_add(app: &AkEditor, batch: &mut AkCardBatch, idx: USize) -> Unit {
        let file: &AkAsset = &app.manifest.records[idx];
        let mut item: AkCardTicket = zero<AkCardTicket>();
        item.key = idx+7; item.guid = file.guid; item.generation = app.browser.generation;
        item.job.root = ak_edit_copy(&app.doc.root); item.job.name = ak_edit_copy(&file.source);
        item.job.bytes = file.bytes; item.job.kind = file.kind;
        item.job.mark = app.browser.cards[idx].pack;
        push(&mut batch.tickets,move item);
    }

    fn ak_cards_next(app: &mut AkEditor, batch: &mut AkCardBatch) -> Unit {
        if app.browser.check == 1 {
            let mut item: AkCardTicket = zero<AkCardTicket>();
            item.job.inventory = true; item.generation = app.browser.generation;
            item.job.root = ak_edit_copy(&app.doc.root);
            if len(&app.browser.archive) != 0 { item.job.name = ak_edit_copy(&app.browser.archive); }
            else if app.project.valid { item.job.name = ak_project_file(&app.project,utf8_bytes("Build/game.akpak")); }
            if len(&item.job.name) != 0 {
                for i in 0..len(&app.manifest.records) {
                    push(&mut item.job.sources,AkCardPath(ak_edit_copy(&app.manifest.records[i].source)));
                }
                push(&mut batch.tickets,move item);
                return;
            }
            app.browser.check = 2;
        }
        let selected: USize = app.browser.selected;
        if selected >= 8 && selected-8 < len(&app.browser.cards) && app.browser.cards[selected-8].check == 0 {
            ak_cards_add(&*app,batch,selected-8);
            return;
        }
        if app.browser.check == 2 {
            let mut bytes: U64 = 0;
            while app.browser.cursor < len(&app.browser.cards) {
                let idx: USize = app.browser.cursor;
                if app.browser.cards[idx].check == 0 {
                    let cost: U64 = app.manifest.records[idx].bytes;
                    if len(&batch.tickets) != 0 && (bytes+cost > 4194304 || len(&batch.tickets) >= 8) { break; }
                    ak_cards_add(&*app,batch,idx);
                    bytes = bytes+cost;
                }
                app.browser.cursor = idx+1;
            }
            if len(&batch.tickets) != 0 { return; }
            app.browser.check = 0;
            app.browser.reorder = app.browser.sort == 4;
        }
        let key: USize = app.desk.card_request;
        app.desk.card_request = 0;
        if key >= 7 && key-7 < len(&app.browser.cards) {
            let code: U32 = app.browser.cards[key-7].check;
            if code == 0 || code == 1 || code == 6 { ak_cards_add(&*app,batch,key-7); }
        }
    }

    fn ak_cards_apply(app: &mut AkEditor, item: &mut AkCardTicket) -> Unit {
        let b: &mut AkBrowser = &mut app.browser;
        if !app.scanned || b.generation != item.generation ||
            !ak_edit_equal(&item.job.root,slice(&app.doc.root,0,len(&app.doc.root))) { return; }
        if !item.complete {
            item.result = zero<AkCardResult>();
            if item.job.inventory { item.result.state.pack.state = 5; }
            else {
                item.result.state.pack = item.job.mark;
                ak_card_fail(&mut item.result.state,"Preview worker interrupted. Retry this asset.");
            }
        }
        if item.job.inventory {
            if b.check != 1 { return; }
            for i in 0..len(&b.cards) {
                if len(&item.result.marks) == len(&b.cards) {
                    b.cards[i].pack = item.result.marks[i];
                    if b.cards[i].pack.state == 4 && b.cards[i].pack.bytes != app.manifest.records[i].bytes {
                        b.cards[i].pack.state = 2;
                    }
                } else { b.cards[i].pack = item.result.state.pack; }
            }
            b.check = 2;
            return;
        }
        let k: USize = item.key;
        if k < 7 || k-7 >= len(&b.cards) || k-7 >= len(&app.manifest.records) ||
            !ak_asset_same_guid(app.manifest.records[k-7].guid,item.guid) { return; }
        if app.desk.card_request == k { app.desk.card_request = 0; }
        b.cards[k-7] = move item.result.state;
        if b.sort == 4 && b.check == 0 { b.reorder = true; }
        if b.selected == k+1 {
            b.status = ak_text_copy(utf8_bytes(ak_card_check_title(b.cards[k-7].check)));
            b.preview = zero<AkFrameBuffer>();
        }
        if len(&item.result.pixels) != 4096 { return; }
        let mut frame: AkFrameBuffer = zero<AkFrameBuffer>();
        frame.width = 64; frame.height = 64; frame.pixels = move item.result.pixels;
        ak_card_cache(&mut app.desk,k,move frame);
    }

    fn ak_cards_tick(app: &mut AkEditor, pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>) -> Bool {
        return ak_cards_step(app,pending,false);
    }

    // Command-line captures have no event loop. Finish selected assets and
    // explicit checks before taking the image, using the same snapshot logic.
    fn ak_cards_capture(app: &mut AkEditor) -> Unit {
        let mut pending: Buffer<Resource<AkBootThread,ak_boot_drop>> = buffer<Resource<AkBootThread,ak_boot_drop>>(0);
        while ak_cards_step(app,&mut pending,true) {}
    }

    fn ak_cards_step(app: &mut AkEditor, pending: &mut Buffer<Resource<AkBootThread,ak_boot_drop>>, capture: Bool) -> Bool {
        let mut changed: Bool = false;
        if len(&*pending) != 0 {
            unsafe {
                let owner: &mut AkBootThread = resource_get_mut(&mut (*pending)[0]);
                if !ak_boot_poll(owner) { return false; }
                let batch: &mut AkCardBatch = &mut owner.cards[0];
                for i in 0..len(&batch.tickets) {
                    let item: &mut AkCardTicket = &mut batch.tickets[i];
                    ak_cards_apply(app,item);
                    if !item.complete {
                        // Only the failing decoder is in error. Requeue all subsequent files.
                        if item.generation == app.browser.generation && app.browser.check == 2 { app.browser.cursor = 0; }
                        break;
                    }
                }
            }
            resize(pending,0);
            changed = true;
        }
        if app.play.active || !app.scanned || len(&app.browser.cards) != len(&app.manifest.records) { return changed; }
        {
            let b: &mut AkBrowser = &mut app.browser;
            if b.reorder && app.drop.kind == 0 { ak_browser_order(b,&app.manifest); changed = true; }
            if b.selected >= 8 && b.selected-8 < len(&b.cards) && b.preview.width == 0 {
                let code: U32 = b.cards[b.selected-8].check;
                if code == 1 || code == 6 {
                    let key: USize = b.selected-1;
                    let at: USize = ak_card_cached(&mut app.desk,key);
                    if at < len(&app.desk.thumbs) && len(&app.desk.thumbs[at].image.pixels) == 4096 && ak_frame_resize(&mut b.preview,64,64) {
                        for i in 0..4096 { b.preview.pixels[i] = app.desk.thumbs[at].image.pixels[i]; }
                        changed = true;
                    } else { app.desk.card_request = key; }
                }
            }
        }
        if changed { app.ui.hud.invalid = true; }
        let checking: Bool = app.browser.check != 0;
        let mut batch: AkCardBatch = zero<AkCardBatch>();
        ak_cards_next(app,&mut batch);
        if len(&batch.tickets) == 0 { return changed || checking; }
        if capture {
            ak_cards_run(&mut batch);
            for i in 0..len(&batch.tickets) { ak_cards_apply(app,&mut batch.tickets[i]); }
            return true;
        }
        let mut data_: Buffer<AkCardBatch> = buffer<AkCardBatch>(0);
        push(&mut data_,move batch);
        unsafe {
            let start: AkVkStatus = ak_worker_launch_batch(pending,buffer<AkBootWork>(0),buffer<AkTexGen>(0),
                move data_,fn_ptr(ak_cards_windows),fn_ptr(ak_cards_linux));
            if start.result != 0 {
                app.browser.check = 0;
                for i in 0..len(&app.browser.cards) {
                    if app.browser.cards[i].check == 0 { ak_card_fail(&mut app.browser.cards[i],"Preview worker unavailable"); }
                }
                ak_desk_note(&mut app.desk,utf8_bytes("Asset worker could not start. Check the system thread limit and rescan."),true);
                return true;
            }
        }
        return changed;
    }
}
