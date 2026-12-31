class_name DefenseActiveData
extends RefCounted

enum Kind { STONE, ARROW, LIGHTNING }

var activeKey: int
var activeName: String
var iconPath: String
var kind: Kind
var speed: int
var delayMs: int
var radius: int
var atk: int
var magicAtk: int
var stunMs: int
var cooldownMs: int
var defaultUnlocked: bool
