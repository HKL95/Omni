precondition(StrataGyro.stick(turn: 0.01, nod: 0, speed: 1, flip: false) == (0, 0))
let full = StrataGyro.stick(turn: 10, nod: 0, speed: 1, flip: false); precondition(full.x == 1 && full.y == 0)
precondition(StrataGyro.stick(turn: 0, nod: 1, speed: 1, flip: true).y < 0)
print("PASS gyro")
