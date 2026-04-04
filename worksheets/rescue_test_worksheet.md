# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | x |  |
| R2 | e |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |
| R6 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Error:  |
| L[1] | Program continues |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

**Error handling:** Steps 1-4 are protected. If an error occurs during those steps, skip to Step 6.

### Step 1: Store a number
Write the number **10** in Register R3.

### Step 2: Store a number
Write the number **0** in Register R4.

### Step 3: Call method
Call the method `/` on Register R3 with arguments R4. Write the result in Register R3.

### Step 4: Copy a value
Copy the value from Register R3 into Register R1 (x).

### Step 5: Skip ahead
Skip ahead to **Step 19**.

### Step 6: Get current error
Read the current error and store it in Register R3.

### Step 7: Read constant
Read the constant **ZeroDivisionError** and write its value in Register R4.

### Step 8: Check error type
Check if the error in Register R3 is a type of Register R4. Write **true** or **false** in Register R4.

### Step 9: Conditional skip
Look at Register R4. If it is truthy (not false and not nil), skip to **Step 11**. Otherwise continue to the next step.

### Step 10: Skip ahead
Skip ahead to **Step 18**.

### Step 11: Copy a value
Copy the value from Register R3 into Register R2 (e).

### Step 12: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

### Step 13: Copy a value
Copy the value from Register R2 (e) into Register R5.

### Step 14: Call method
Call the method `message` on Register R5 with no arguments. Write the result in Register R5.

### Step 15: Call method
Call the method `+` on Register R4 with arguments R5. Write the result in Register R4.

### Step 16: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 17: Skip ahead
Skip ahead to **Step 19**.

### Step 18: Re-raise error
If Register R3 contains an error, raise it (go to the error handler).

### Step 19: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R4.

### Step 20: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 21: Return
The program is done. The result is the value in Register R3.

### Step 22: Done
**STOP.** The program is complete.