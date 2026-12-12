module ak.editor.graph
import ak.editor.dynamics

native {
    record AkGraphUI repr(C) {
        open: Bool; selected: USize; page: USize; pan_x: I32; pan_y: I32; start_x: I32; start_y: I32; dx: I32; dy: I32;
    }

    fn ak_graph_change(doc: &mut AkDocument, action: U32, id: USize, pin: USize, source: U32, value: AkVec3,
        x: I32, y: I32) -> Bool {
        if ak_ecs_row(&doc.live.scene.world,doc.live.selected) == 0 { return false; }
        let slot: USize = cast<USize>(doc.live.selected.index)-1;
        if (doc.live.scene.world.entities[slot].components & U32(80)) != 16 { return false; }
        let mut next: AkEditState = ak_edit_branch(&doc.live);
        {
            let nodes: &mut Buffer<AkShaderNode> = &mut next.scene.world.entities[slot].shader;
            if len(nodes) == 0 { push(nodes,ak_shader_node(0,395,28)); }
            let count: USize = len(nodes);
            if action == 1 {
                if source == 0 || source >= 50 || count >= 33 { return ak_edit_fail(doc,"Shader node limit or type",utf8_bytes(""),0); }
                let mut node: AkShaderNode = ak_shader_node(source,x,y);
                node.value = value;
                push(nodes,node);
            } else if id >= count { return false; }
            else if action == 2 {
                if pin >= ak_shader_inputs(nodes[id].op) || cast<USize>(source) >= count { return false; }
                nodes[id].pins[pin] = source;
            } else if action == 3 && id != 0 { nodes[id].value = value; }
            else if action == 4 { nodes[id].x = x; nodes[id].y = y; }
            else if action == 5 && id != 0 {
                for i in id..count-1 { nodes[i] = nodes[i+1]; }
                resize(nodes,count-1);
                for i in 0..count-1 {
                    for j in 0..7 {
                        let edge: USize = cast<USize>(nodes[i].pins[j]);
                        if edge == id { nodes[i].pins[j] = 0; }
                        else if edge > id { nodes[i].pins[j] = cast<U32>(edge-1); }
                    }
                }
            } else { return false; }
            if !ak_shader_order(&*nodes).valid { return ak_edit_fail(doc,"Invalid shader link or cycle",utf8_bytes(""),0); }
        }
        return ak_edit_apply(doc,move next,action != 4,false);
    }

    fn ak_graph_line(doc: &mut AkDocument, input: Slice<U8>) -> Bool {
        let mut cursor: AkSceneCursor = AkSceneCursor(0,true);
        let cmd: AkSceneSpan = ak_scene_word(input,&mut cursor);
        let mut action: U32 = 0;
        let mut source: U32 = 0;
        let mut id: USize = 0;
        let mut pin: USize = 0;
        let mut x: I64 = 0;
        let mut y: I64 = 0;
        let mut value: AkVec3 = zero<AkVec3>();
        if ak_scene_equals(input,cmd,utf8_bytes("add")) {
            action = 1;
            let name: AkSceneSpan = ak_scene_text(input,&mut cursor,true);
            for i in 1..50 {
                if ak_scene_equals(input,name,utf8_bytes(ak_shader_name(cast<U32>(i)))) { source = cast<U32>(i); }
            }
            x = ak_scene_i64(input,&mut cursor);
            y = ak_scene_i64(input,&mut cursor);
            value = ak_shader_node(source,0,0).value;
            ak_scene_skip_space(input,&mut cursor);
            if cursor.next < len(input) { value = ak_scene_read_vec3(input,&mut cursor); }
        } else {
            id = cast<USize>(ak_scene_u32(input,&mut cursor));
            if ak_scene_equals(input,cmd,utf8_bytes("link")) {
                action = 2; pin = cast<USize>(ak_scene_u32(input,&mut cursor)); source = ak_scene_u32(input,&mut cursor);
            } else if ak_scene_equals(input,cmd,utf8_bytes("value")) { action = 3; value = ak_scene_read_vec3(input,&mut cursor); }
            else if ak_scene_equals(input,cmd,utf8_bytes("move")) { action = 4; x = ak_scene_i64(input,&mut cursor); y = ak_scene_i64(input,&mut cursor); }
            else if ak_scene_equals(input,cmd,utf8_bytes("delete")) { action = 5; }
        }
        ak_scene_skip_space(input,&mut cursor);
        if !cursor.valid || cursor.next != len(input) || x < -8192 || y < -8192 || x > 8192 || y > 8192 { return false; }
        return ak_graph_change(doc,action,id,pin,source,value,cast<I32>(x),cast<I32>(y));
    }
}
