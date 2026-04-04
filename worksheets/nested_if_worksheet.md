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

### Constants
| # | Value |
|---|-------|
| L[0] | big |
| L[1] | medium |
| L[2] | small |

### Output
medium

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Store a number
Write the number **7** in Register R2.

### Step 2: Copy a value
Copy the value from Register R2 into Register R1 (x).

### Step 3: Copy a value
Copy the value from Register R1 (x) into Register R2.

### Step 4: Store a number
Write the number **10** in Register R3.

### Step 5: Call method
Call the method `>` on Register R2 with arguments R3. Write the result in Register R2.

### Step 6: Conditional skip
Look at Register R2. If it is falsy (false or nil), skip to **Step 10**. Otherwise continue to the next step.

### Step 7: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R3.

### Step 8: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 9: Skip ahead
Skip ahead to **Step 19**.

### Step 10: Copy a value
Copy the value from Register R1 (x) into Register R2.

### Step 11: Store a number
Write the number **5** in Register R3.

### Step 12: Call method
Call the method `>` on Register R2 with arguments R3. Write the result in Register R2.

### Step 13: Conditional skip
Look at Register R2. If it is falsy (false or nil), skip to **Step 17**. Otherwise continue to the next step.

### Step 14: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R3.

### Step 15: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 16: Skip ahead
Skip ahead to **Step 19**.

### Step 17: Store text
Look up Constant #2 in the Constants table. Write a copy of that text in Register R3.

### Step 18: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 19: Return
The program is done. The result is the value in Register R2.

### Step 20: Done
**STOP.** The program is complete.