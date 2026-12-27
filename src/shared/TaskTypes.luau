-- What the server tells Students about each task. Types only.
export type TaskState = "Available" | "InProgress" | "Complete"
export type TaskPlace = { id: number, typeName: string, position: Vector3, state: TaskState }

return table.freeze({})
