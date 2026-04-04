# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | result |  |
| R2 | i |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] |  |
| L[1] | ,  |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R3.

### Step 2: Copy a value
Copy the value from Register R3 into Register R1 (result).

### Step 3: Store a number
Write the number **1** in Register R3.

### Step 4: Copy a value
Copy the value from Register R3 into Register R2 (i).

### Step 5: Copy a value
Copy the value from Register R2 (i) into Register R3.

### Step 6: Store a number
Write the number **5** in Register R4.

### Step 7: Call method
Call the method `<=` on Register R3 with arguments R4. Write the result in Register R3.

### Step 8: Conditional skip
Look at Register R3. If it is falsy (false or nil), skip to **Step 27**. Otherwise continue to the next step.

### Step 9: Copy a value
Copy the value from Register R1 (result) into Register R3.

### Step 10: Copy a value
Copy the value from Register R2 (i) into Register R4.

### Step 11: Call method
Call the method `to_s` on Register R4 with no arguments. Write the result in Register R4.

### Step 12: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

### Step 13: Copy a value
Copy the value from Register R3 into Register R1 (result).

### Step 14: Copy a value
Copy the value from Register R2 (i) into Register R3.

### Step 15: Store a number
Write the number **5** in Register R4.

### Step 16: Call method
Call the method `<` on Register R3 with arguments R4. Write the result in Register R3.

### Step 17: Conditional skip
Look at Register R3. If it is falsy (false or nil), skip to **Step 22**. Otherwise continue to the next step.

### Step 18: Copy a value
Copy the value from Register R1 (result) into Register R3.

### Step 19: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R4.

### Step 20: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

### Step 21: Copy a value
Copy the value from Register R3 into Register R1 (result).

### Step 22: Copy a value
Copy the value from Register R2 (i) into Register R3.

### Step 23: Store a number
Write the number **1** in Register R4.

### Step 24: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

### Step 25: Copy a value
Copy the value from Register R3 into Register R2 (i).

### Step 26: Skip ahead
Skip ahead to **Step 5**.

### Step 27: Copy a value
Copy the value from Register R1 (result) into Register R4.

### Step 28: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 29: Return
The program is done. The result is the value in Register R3.

### Step 30: Done
**STOP.** The program is complete.