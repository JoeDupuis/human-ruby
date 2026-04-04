# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 |  |  |
| R2 |  |  |
| R3 |  |  |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Store a number
Write the number **10** in Register R1.

### Step 2: Store a number
Write the number **20** in Register R2.

### Step 3: Store a number
Write the number **30** in Register R3.

### Step 4: Create a list
Create a new list containing the values from Register R1 through Register R3. Store the list in Register R1.

### Step 5: Prepare block
Prepare a block from **Section 1**. Store it in Register R2.

### Step 6: Iterate with each
For each item in Register R1, run **Section 1** with that item as the block argument. After all items are processed, write the original value back in Register R1.

### Step 7: Return
The program is done. The result is the value in Register R1.

### Step 8: Done
**STOP.** The program is complete.

---

## Block (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | x |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |
| R6 |  |  |

### Steps

Follow these steps IN ORDER for each iteration of the block.

#### Step 1.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 1.2: Copy a value
Copy the value from Register R1 (x) into Register R4.

#### Step 1.3: Store a number
Write the number **2** in Register R5.

#### Step 1.4: Call method
Call the method `*` on Register R4 with arguments R5. Write the result in Register R4.

#### Step 1.5: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

#### Step 1.6: Return
Return from this block. The result is the value in Register R3.