import gdb, json, os
root = os.environ['UFDA_IMAGE_ROOT']
fixture = os.environ['UFDA_IMAGE_FIXTURE']
expected = json.load(open(fixture + '/projection-inputs.json'))['expressions']
conditions = {row['rendered'].strip(): row for row in expected if row['kind'] == 'condition'}
parsed = {}
captured = set()

def reg(name):
    return int(gdb.parse_and_eval('$' + name)) & ((1 << 64) - 1)

def u64(address):
    return int.from_bytes(gdb.selected_inferior().read_memory(address,8).tobytes(), 'little')

def append(entry):
    with open(root + '/index.jsonl', 'a') as f:
        f.write(json.dumps(entry, sort_keys=True) + '\n')

class Return(gdb.FinishBreakpoint):
    def __init__(self, storage, row, scope, block):
        super().__init__(gdb.newest_frame(), internal=True)
        self.storage, self.row, self.scope, self.block = storage, row, scope, block
    def stop(self):
        try:
            p = u64(self.storage)
            if p:
                if self.row is None:
                    parsed.pop(p, None)
                else:
                    parsed[p] = self.row, self.scope, self.block
        except gdb.error as e:
            print('IMAGE_PARSE_RETURN_ERROR', str(e), flush=True)
        return False

class Parser(gdb.Breakpoint):
    def stop(self):
        try:
            text = gdb.parse_and_eval('*(char **)$rsi').string(errors='replace').strip()
            row = conditions.get(text)
            Return(reg('rdi'), row, reg('rdx'), reg('rcx'))
        except (gdb.error, ValueError) as e:
            print('IMAGE_PARSE_ERROR', str(e), flush=True)
        return False

def breakpoint_frame():
    frame = gdb.newest_frame()
    while frame:
        if 'bpstat_check_breakpoint_conditions' in (frame.name() or ''):
            return True
        frame = frame.older()
    return False

class Evaluate(gdb.Breakpoint):
    def stop(self):
        try:
            this = reg('rdi')
            found = parsed.get(this)
            if found is None or not breakpoint_frame():
                return False
            row, scope, block = found
            expression_id = row['id']
            if expression_id in captured:
                return False
            path = root + '/' + expression_id + '.core'
            gdb.execute('generate-core-file ' + path, to_string=True)
            if os.path.getsize(path) <= 64:
                raise RuntimeError('empty core')
            captured.add(expression_id)
            append(dict(id=expression_id, file=expression_id + '.core', size=os.path.getsize(path),
                        pid=gdb.selected_inferior().pid, gdb_pc=reg('rip'), gdb_sp=reg('rsp'),
                        expression_ptr=this, lexical_pc=scope, lexical_block=block,
                        expected_type=reg('rsi'), eval_mode=reg('rdx'),
                        normalized_gdb_pc=0xe73370, location=row.get('location_rendered'),
                        capture='before condition evaluation at QEMU breakpoint candidate'))
            print('IMAGE_SAVED', expression_id, os.path.getsize(path), flush=True)
        except (gdb.error, OSError, RuntimeError) as e:
            print('IMAGE_EVAL_ERROR', str(e), flush=True)
        return False

Parser('*parse_exp_1', internal=True)
Evaluate("*'expression::evaluate(type*, noside)'", internal=True)
