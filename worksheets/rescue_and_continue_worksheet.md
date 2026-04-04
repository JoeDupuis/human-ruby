# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | e |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Starting |
| L[1] | test error |
| L[2] | This won't print |
| L[3] | Caught:  |
| L[4] | Done |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

**Error handling:** Steps 1-6 are protected. If an error occurs during those steps, skip to Step 8.

### Step 1: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R3.

### Step 2: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 3: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R3.

### Step 4: Call method
Call the method `raise` on self with arguments R3. Write the result in Register R2.

### Step 5: Store text
Look up Constant #2 in the Constants table. Write a copy of that text in Register R3.

### Step 6: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 7: Skip ahead
Skip ahead to **Step 21**.

### Step 8: Get current error
Read the current error and store it in Register R2.

### Step 9: Read constant
Read the constant **StandardError** and write its value in Register R3.

### Step 10: Check error type
Check if the error in Register R2 is a type of Register R3. Write **true** or **false** in Register R3.

### Step 11: Conditional skip
Look at Register R3. If it is truthy (not false and not nil), skip to **Step 13**. Otherwise continue to the next step.

### Step 12: Skip ahead
Skip ahead to **Step 20**.

### Step 13: Copy a value
Copy the value from Register R2 into Register R1 (e).

### Step 14: Store text
Look up Constant #3 in the Constants table. Write a copy of that text in Register R3.

### Step 15: Copy a value
Copy the value from Register R1 (e) into Register R4.

### Step 16: Call method
Call the method `message` on Register R4 with no arguments. Write the result in Register R4.

### Step 17: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

### Step 18: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 19: Skip ahead
Skip ahead to **Step 21**.

### Step 20: Re-raise error
If Register R2 contains an error, raise it (go to the error handler).

### Step 21: Store text
Look up Constant #4 in the Constants table. Write a copy of that text in Register R3.

### Step 22: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 23: Return
The program is done. The result is the value in Register R2.

### Step 24: Done
**STOP.** The program is complete.