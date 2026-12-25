class_name DialogueGreetings
extends RefCounted
## Written by the Dialogue Desk (Export for Godot). Which visitor greeting sets
## (v<n> in visitors.dialogue) each attribute can use. A visitor's FIRST attribute
## picks one of its sets. Edit in the Desk, or by hand and then "Import from game".

const SETS := {
	"Paranoid": [11, 12, 23, 26],
	"Gossip": [2, 18, 24, 27],
	"Thief": [5, 1, 25, 28],
	"Hoarder": [15, 29, 30, 31],
	"Lone wolf": [8, 3, 17, 32],
	"Hothead": [6, 33, 34, 35],
	"Nerd": [10, 13, 36, 37, 40],
	"Schemer": [21, 38, 39, 41],
	"Charmer": [7, 19, 42, 43],
	"Ideologue": [16, 14, 44, 45],
	"Survivalist": [4, 22, 46],
	"Team player": [9, 20],
}
