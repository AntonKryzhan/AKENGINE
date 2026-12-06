module ak.input

native {
    record AkInputKey repr(C) { code: U64; down: Bool; pressed: Bool; modifiers: U32; }
    record AkInputState repr(C) { keys: Buffer<AkInputKey>; unfocused: Bool; }
    record AkInputBinding repr(C) { action: U32; key: U64; contexts: U32; held: Bool; ctrl: U32; shift: U32; }
    record AkInputActions repr(C) { pressed: U64; active: U64; ctrl: Bool; shift: Bool; }

    fn ak_input_index(input: &AkInputState, code: U64) -> USize {
        for i in 0..len(&input.keys) {
            if input.keys[i].code == code { return i; }
        }
        return len(&input.keys);
    }

    fn ak_input_key(input: &AkInputState, code: U64) -> AkInputKey {
        let index: USize = ak_input_index(input,code);
        if index < len(&input.keys) { return input.keys[index]; }
        return zero<AkInputKey>();
    }

    fn ak_input_modifiers(input: &AkInputState) -> U32 {
        let mut mask: U32 = 0;
        if ak_input_key(input,0x1ffe3).down || ak_input_key(input,0x1ffe4).down { mask = mask | 1; }
        if ak_input_key(input,0x1ffe1).down || ak_input_key(input,0x1ffe2).down { mask = mask | 2; }
        return mask;
    }

    fn ak_input_event(input: &mut AkInputState, event: &Array<U64,4>) -> Unit {
        let kind: U64 = event[0];
        if kind == 12 {
            input.unfocused = event[1] == 0;
            if input.unfocused { resize(&mut input.keys,0); }
            return;
        }
        if input.unfocused || (kind != 10 && kind != 11) || event[1] == 0 { return; }
        let code: U64 = event[1];
        let index: USize = ak_input_index(input,code);
        if kind == 11 {
            if index < len(&input.keys) { input.keys[index].down = false; }
            return;
        }
        if index < len(&input.keys) && input.keys[index].down { return; }

        let mods: U32 = ak_input_modifiers(input);
        let fresh: Bool = event[2] == 0;
        if index == len(&input.keys) {
            push(&mut input.keys,AkInputKey(code,true,fresh,mods));
        } else {
            input.keys[index].down = true;
            if fresh {
                input.keys[index].pressed = true;
                input.keys[index].modifiers = mods;
            }
        }
    }

    fn ak_input_finish(input: &mut AkInputState) -> Unit {
        let mut kept: USize = 0;
        for i in 0..len(&input.keys) {
            let item: AkInputKey = input.keys[i];
            if item.down {
                input.keys[kept] = AkInputKey(item.code,true,false,0);
                kept = kept + 1;
            }
        }
        resize(&mut input.keys,kept);
    }

    fn ak_input_modifier_rule(down: Bool, rule: U32) -> Bool {
        return rule == 0 || (rule == 1 && down) || (rule == 2 && !down);
    }

    fn ak_input_binding_modifiers(mask: U32, binding: AkInputBinding) -> Bool {
        return ak_input_modifier_rule((mask & 1) != 0,binding.ctrl) &&
            ak_input_modifier_rule((mask & 2) != 0,binding.shift);
    }

    fn ak_input_evaluate(input: &AkInputState, bindings: &Buffer<AkInputBinding>, context: U32) -> AkInputActions {
        let mods: U32 = ak_input_modifiers(input);
        let mut result: AkInputActions = AkInputActions(0,0,(mods & 1) != 0,(mods & 2) != 0);
        for i in 0..len(bindings) {
            let binding: AkInputBinding = bindings[i];
            if (binding.contexts & context) == 0 || binding.action >= 64 { continue; }
            let key: AkInputKey = ak_input_key(input,binding.key);
            let edge: Bool = key.pressed && ak_input_binding_modifiers(key.modifiers,binding);
            let down: Bool = key.down && ak_input_binding_modifiers(mods,binding);
            let bit: U64 = U64(1) << cast<U64>(binding.action);
            if !binding.held && edge { result.pressed = result.pressed | bit; }
            if edge || (binding.held && down) { result.active = result.active | bit; }
        }
        return result;
    }

    fn ak_input_triggered(bits: U64, action: U32) -> Bool {
        return action < 64 && (bits & (U64(1) << cast<U64>(action))) != 0;
    }

    fn ak_input_axis(actions: AkInputActions, negative: U32, positive: U32) -> F32 {
        let mut value: F32 = 0.0;
        if ak_input_triggered(actions.active,negative) { value = value - 1.0; }
        if ak_input_triggered(actions.active,positive) { value = value + 1.0; }
        return value;
    }

    fn ak_input_ascii(key: Utf8) -> U64 {
        let bytes: Slice<U8> = utf8_bytes(key);
        return cast<U64>(bytes[0]);
    }

    fn ak_input_defaults() -> Buffer<AkInputBinding> {
        // Action IDs follow InputAction. Context bits are editor, text entry and player.
        let mut map_: Buffer<AkInputBinding> = buffer<AkInputBinding>(0);
        push(&mut map_,AkInputBinding(0,0x1ff1b,7,false,0,0)); // Cancel
        push(&mut map_,AkInputBinding(1,0x1ff0d,2,false,0,0)); // Confirm
        push(&mut map_,AkInputBinding(2,0x1ff08,2,false,0,0)); // RenameBackspace
        push(&mut map_,AkInputBinding(3,ak_input_ascii("n"),1,false,2,0)); // NewEntity
        push(&mut map_,AkInputBinding(4,0x1ffff,1,false,0,0)); // DeleteSelection
        push(&mut map_,AkInputBinding(5,ak_input_ascii("s"),1,false,1,0)); // SaveScene
        push(&mut map_,AkInputBinding(6,ak_input_ascii("l"),1,false,1,0)); // LoadScene
        push(&mut map_,AkInputBinding(7,ak_input_ascii("r"),1,false,2,0)); // RescanAssets
        push(&mut map_,AkInputBinding(8,ak_input_ascii("z"),1,false,1,0)); // Undo
        push(&mut map_,AkInputBinding(9,ak_input_ascii("y"),1,false,1,0)); // Redo
        push(&mut map_,AkInputBinding(10,ak_input_ascii("d"),1,false,1,0)); // DuplicateSelection
        push(&mut map_,AkInputBinding(11,ak_input_ascii("f"),1,false,2,0)); // FocusSelection
        push(&mut map_,AkInputBinding(12,0x1ff50,1,false,0,0)); // ResetViewport
        push(&mut map_,AkInputBinding(13,ak_input_ascii("g"),1,false,2,0)); // ToggleGridSnap
        push(&mut map_,AkInputBinding(14,0x1ff52,1,false,0,0)); // SelectPrevious
        push(&mut map_,AkInputBinding(15,0x1ff54,1,false,0,0)); // SelectNext
        push(&mut map_,AkInputBinding(16,0x1ffbf,1,false,0,0)); // RenameSelection
        push(&mut map_,AkInputBinding(17,ak_input_ascii("w"),5,true,2,0)); // MoveForward
        push(&mut map_,AkInputBinding(18,ak_input_ascii("s"),5,true,2,0)); // MoveBackward
        push(&mut map_,AkInputBinding(19,ak_input_ascii("a"),5,true,2,0)); // MoveLeft
        push(&mut map_,AkInputBinding(20,ak_input_ascii("d"),5,true,2,0)); // MoveRight
        push(&mut map_,AkInputBinding(21,ak_input_ascii("q"),5,true,2,0)); // MoveDown
        push(&mut map_,AkInputBinding(22,ak_input_ascii("e"),5,true,2,0)); // MoveUp
        push(&mut map_,AkInputBinding(23,0x1ff51,5,true,2,0)); // RotateYawLeft
        push(&mut map_,AkInputBinding(24,0x1ff53,5,true,2,0)); // RotateYawRight
        push(&mut map_,AkInputBinding(25,ak_input_ascii("i"),5,true,2,0)); // RotatePitchUp
        push(&mut map_,AkInputBinding(26,ak_input_ascii("k"),5,true,2,0)); // RotatePitchDown
        push(&mut map_,AkInputBinding(27,ak_input_ascii("j"),1,true,2,0)); // RotateRollLeft
        push(&mut map_,AkInputBinding(28,ak_input_ascii("="),1,true,2,0)); // ScaleUp
        push(&mut map_,AkInputBinding(29,ak_input_ascii("-"),1,true,2,0)); // ScaleDown
        push(&mut map_,AkInputBinding(23,ak_input_ascii("j"),4,true,2,0));
        push(&mut map_,AkInputBinding(24,ak_input_ascii("l"),4,true,2,0));
        push(&mut map_,AkInputBinding(25,0x1ff52,4,true,2,0));
        push(&mut map_,AkInputBinding(26,0x1ff54,4,true,2,0));
        push(&mut map_,AkInputBinding(30,ak_input_ascii(" "),4,false,2,0)); // Jump
        return move map_;
    }
}
