class_name PlaytestHeap
extends RefCounted
## A small binary min-heap for the crew's path search (priority, value).

var _p: PackedFloat32Array = []
var _v: Array = []


func is_empty() -> bool:
	return _v.is_empty()


func push(pri: float, val: Variant) -> void:
	_p.push_back(pri)
	_v.push_back(val)
	var i := _v.size() - 1
	while i > 0:
		var up := (i - 1) / 2
		if _p[up] <= _p[i]:
			break
		_swap(i, up)
		i = up


func pop() -> Variant:
	var top = _v[0]
	var last := _v.size() - 1
	_swap(0, last)
	_p.resize(last)
	_v.resize(last)
	var i := 0
	while true:
		var l := i * 2 + 1
		var r := l + 1
		var m := i
		if l < last and _p[l] < _p[m]:
			m = l
		if r < last and _p[r] < _p[m]:
			m = r
		if m == i:
			break
		_swap(i, m)
		i = m
	return top


func _swap(a: int, b: int) -> void:
	var tp := _p[a]
	_p[a] = _p[b]
	_p[b] = tp
	var tv = _v[a]
	_v[a] = _v[b]
	_v[b] = tv
