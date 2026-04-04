# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 |  |  |
| R2 |  |  |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Store a number
Write the number **5** in Register R1.

### Step 2: Prepare block
Prepare a block from **Section 1**. Store it in Register R2.

### Step 3: Repeat N times
Repeat **Section 1** for each number from **0** up to (but not including) the number in Register R1. Each time, pass the current number as the block argument. After all repetitions, write the original number in Register R1.

### Step 4: Return
The program is done. The result is the value in Register R1.

### Step 5: Done
**STOP.** The program is complete.

---

## Block (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | i |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Steps

Follow these steps IN ORDER for each iteration of the block.

#### Step 1.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 1.2: Copy a value
Copy the value from Register R1 (i) into Register R4.

#### Step 1.3: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

#### Step 1.4: Return
Return from this block. The result is the value in Register R3.