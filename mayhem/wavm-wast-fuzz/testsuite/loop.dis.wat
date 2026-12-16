(module
  (type $0 (func (param i32)))
  (type $1 (func (param i64) (result i64)))
  (type $2 (func (param v128 v128) (result v128)))
  (type $3 (func (param f32) (result i32)))
  (import "env" "log" (func $log (param i32)))
  (table $4  2 funcref)
  (global $5  (mut i32) (i32.const 0))
  (export "fact" (func $fact))
  (export "count" (func $7))
  (export "simd" (func $8))
  (export "trunc" (func $9))
  (elem $6 (i32.const 0)
    $fact $fact)
  
  (func $fact (type $1)
    (param $0 i64)
    (result i64)
    local.get $0
    i64.eqz
    if $if (result i64)
      i64.const 1
    else
      local.get $0
      local.get $0
      i64.const 1
      i64.sub
      call $fact
      i64.mul
    end ;; $if
    )
  
  (func $7 (type $0)
    (param $0 i32)
    block $block
      loop $loop
        local.get $0
        i32.eqz
        br_if $block
        local.get $0
        call $log
        local.get $0
        i32.const 1
        i32.sub
        local.set $0
        br $loop
      end ;; $loop
    end ;; $block
    )
  
  (func $8 (type $2)
    (param $0 v128)
    (param $1 v128)
    (result v128)
    local.get $0
    local.get $1
    i32x4.add
    )
  
  (func $9 (type $3)
    (param $0 f32)
    (result i32)
    local.get $0
    i32.trunc_sat_f32_s
    ))