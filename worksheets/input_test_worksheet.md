# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | x |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | You said:  |

### Output
You said: hello

### Input Values
(Pre-filled input values, used in order when an INPUT step appears)
1. "hello"

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Input
**INPUT** — Take the next value from the **Input Values** section ("hello") and write it in Register R2.

### Step 2: Copy a value
Copy the value from Register R2 into Register R1 (x).

### Step 3: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R3.

### Step 4: Copy a value
Copy the value from Register R1 (x) into Register R4.

### Step 5: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

### Step 6: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 7: Return
The program is done. The result is the value in Register R2.

### Step 8: Done
**STOP.** The program is complete.