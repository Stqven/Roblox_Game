-- The words for what a player is and what they are doing. Types only.
export type Role = "None" | "Student" | "Chaser"
-- A caught Student ends in "Spectating".
export type Status = "Lobby" | "Alive" | "Grabbed" | "Spectating"
-- How much the Chaser can see. Shared/Vision holds the numbers.
export type VisionState = "Tunnel" | "Noise" | "Full"

return table.freeze({})
