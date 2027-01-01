-- Test only. What a client reports to the server, so that the type check covers both sides. Types only.

-- How much of the screen a body covers, over some frames.
export type Cover = {
	frames: number,
	near: number,
	nearPart: string,
	nearShare: number,
	most: number,
	mostPart: string,
	covered: number,
	middle: number,
	middlePart: string,
}
-- away leaves out the height for a moment after the eyes' height changes, as the view takes time to follow.
-- low and height are the view's lowest and last height above the floor, side how far it moved along the
-- floor, and fastest its quickest move up or down, in studs/s, by the time each frame was given. Frames in
-- which something overhead held the view down count in pushed instead. inOneStep is how fast the quickest
-- move would have been if the view had gone down with the eyes at once: slow frames make that small too.
export type Sample = {
	low: number,
	height: number,
	side: number,
	fastest: number,
	pushed: number,
	inOneStep: number,
	away: number,
	tilt: number,
	moved: number,
	turned: number,
	off: number,
	shown: number,
	frames: number,
	near: number,
	part: string,
	limbs: string,
	inside: number,
}
-- seconds is from the first frame that shows the run to the last. gap is the longest between two frames of
-- any kind about the run, and drawn how many the screen drew in all, with a run or without.
export type WallRun = {
	drawn: number,
	frames: number,
	seconds: number,
	gap: number,
	tilt: number,
	away: number,
	travelled: number,
	followed: number,
	inside: number,
	heads: number,
	cover: Cover,
}
-- The runner's own screen.
export type OwnRun = { frames: number, roll: number, lean: number, cover: Cover }
export type Run = { top: number, slid: boolean }
export type Arms = { Left: boolean, Right: boolean, running: boolean }
export type RoomWalk = { frames: number, moved: number, turned: number, cuts: number, gap: number, lost: number }
export type Handover = {
	first: number,
	second: number,
	other: number,
	stayed: number,
	early: number,
	took: number,
}
export type Cold = {
	before: number,
	after: number,
	loadedIn: number,
	paused: number,
	pausedNow: boolean,
	body: boolean,
}
export type Typing = { focused: boolean, elsewhere: boolean, pressed: number }
export type Unloaded = { frames: number, kept: number, left: number, school: number }
-- What a Student carries: its parts, how many of them show, and whether its label does. prompts is whether
-- this client can be shown any, and held whether it draws one in its own hand.
export type Item = { frames: number, parts: number, shown: number, label: boolean, prompts: boolean, held: boolean }
export type Looks = { view: number, head: number }
export type View = {
	type: string,
	mine: boolean,
	humanoid: string,
	subject: string,
	room: string,
	position: Vector3,
	panel: boolean,
	name: string,
	buttons: boolean,
	timer: string,
	tasks: string,
	result: string,
	spotted: number,
	mouse: string,
	acts: boolean,
}

return table.freeze({})
