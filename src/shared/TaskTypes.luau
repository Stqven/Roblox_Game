-- What the server tells Students about each task. Types only.
export type TaskState = "Available" | "InProgress" | "Complete"
-- What a Student has to match. Never sent to the Chaser.
export type Clue = { number: number, symbol: string }
export type TaskPlace = { id: number, typeName: string, position: Vector3, state: TaskState, clue: Clue? }

return table.freeze({})
