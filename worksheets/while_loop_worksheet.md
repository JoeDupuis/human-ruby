# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | i |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |

### Output
0
1
2

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Store a number
Write the number **0** in Register R2.

### Step 2: Copy a value
Copy the value from Register R2 into Register R1 (i).

### Step 3: Copy a value
Copy the value from Register R1 (i) into Register R2.

### Step 4: Store a number
Write the number **3** in Register R3.

### Step 5: Call method
Call the method `<` on Register R2 with arguments R3. Write the result in Register R2.

### Step 6: Conditional skip
Look at Register R2. If it is falsy (false or nil), skip to **Step 14**. Otherwise continue to the next step.

### Step 7: Copy a value
Copy the value from Register R1 (i) into Register R3.

### Step 8: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 9: Copy a value
Copy the value from Register R1 (i) into Register R2.

### Step 10: Store a number
Write the number **1** in Register R3.

### Step 11: Call method
Call the method `+` on Register R2 with arguments R3. Write the result in Register R2.

### Step 12: Copy a value
Copy the value from Register R2 into Register R1 (i).

### Step 13: Skip ahead
Skip ahead to **Step 3**.

### Step 14: Clear a register
Write **nil** (nothing/empty) in Register R2.

### Step 15: Return
The program is done. The result is the value in Register R2.

### Step 16: Done
**STOP.** The program is complete.