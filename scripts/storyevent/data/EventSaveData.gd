class_name EventSaveData
extends RefCounted

var activeEventId: String = ""

var pendingEventIds: Array[String] = []

var triggeredOneShotEventIds: Array[String] = []

var remainingCooldowns: Dictionary[String, int] = {}
