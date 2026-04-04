# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | name |  |
| R2 | age |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |
| R6 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Hello  |
| L[1] | , you are  |
| L[2] |  years old! |

### Output
(Write any program output here, one line per puts/print call)

### Input Values
(Pre-filled input values, used in order when an INPUT step appears)
1. "Alice"
2. "25"

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Input
**INPUT** — Take the next value from the **Input Values** section ("Alice") and write it in Register R3.

### Step 2: Copy a value
Copy the value from Register R3 into Register R1 (name).

### Step 3: Input
**INPUT** — Take the next value from the **Input Values** section ("25") and write it in Register R3.

### Step 4: Copy a value
Copy the value from Register R3 into Register R2 (age).

### Step 5: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

### Step 6: Copy a value
Copy the value from Register R1 (name) into Register R5.

### Step 7: Call method
Call the method `+` on Register R4 with arguments R5. Write the result in Register R4.

### Step 8: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R5.

### Step 9: Call method
Call the method `+` on Register R4 with arguments R5. Write the result in Register R4.

### Step 10: Copy a value
Copy the value from Register R2 (age) into Register R5.

### Step 11: Call method
Call the method `+` on Register R4 with arguments R5. Write the result in Register R4.

### Step 12: Store text
Look up Constant #2 in the Constants table. Write a copy of that text in Register R5.

### Step 13: Call method
Call the method `+` on Register R4 with arguments R5. Write the result in Register R4.

### Step 14: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 15: Return
The program is done. The result is the value in Register R3.

### Step 16: Done
**STOP.** The program is complete.