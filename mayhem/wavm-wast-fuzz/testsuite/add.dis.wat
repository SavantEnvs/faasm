(module
  (type $0 (func (param i32 i32) (result i32)))
  (type $1 (func (param i32 i32)))
  (memory $2  1)
  (export "mem" (memory $2))
  (export "add" (func $add))
  (export "store" (func $4))
  
  (func $add (type $0)
    (param $0 i32)
    (param $1 i32)
    (result i32)
    local.get $0
    local.get $1
    i32.add
    )
  
  (func $4 (type $1)
    (param $0 i32)
    (param $1 i32)
    local.get $0
    local.get $1
    i32.store
    )
  
  (data $3 (i32.const 16)
    "faasm"))