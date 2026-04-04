# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | x |  |
| R2 | y |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | both |
| L[1] | only x |
| L[2] | neither |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Store true
Write **true** in Register R3.

### Step 2: Copy a value
Copy the value from Register R3 into Register R1 (x).

### Step 3: Store false
Write **false** in Register R3.

### Step 4: Copy a value
Copy the value from Register R3 into Register R2 (y).

### Step 5: Copy a value
Copy the value from Register R1 (x) into Register R3.

### Step 6: Conditional skip
Look at Register R3. If it is falsy (false or nil), skip to **Step 15**. Otherwise continue to the next step.

### Step 7: Copy a value
Copy the value from Register R2 (y) into Register R3.

### Step 8: Conditional skip
Look at Register R3. If it is falsy (false or nil), skip to **Step 12**. Otherwise continue to the next step.

### Step 9: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

### Step 10: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 11: Skip ahead
Skip ahead to **Step 14**.

### Step 12: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R4.

### Step 13: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 14: Skip ahead
Skip ahead to **Step 17**.

### Step 15: Store text
Look up Constant #2 in the Constants table. Write a copy of that text in Register R4.

### Step 16: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

### Step 17: Return
The program is done. The result is the value in Register R3.

### Step 18: Done
**STOP.** The program is complete.