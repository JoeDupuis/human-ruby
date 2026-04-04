# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 |  |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Define method
Define a method called `factorial`. Its instructions are in **Section 1** below.

### Step 2: Store a number
Write the number **5** in Register R3.

### Step 3: Call method
Call the method `factorial` on self with arguments R3. Write the result in Register R2.

### Step 4: Display
Read the value in Register R2. Write it on a new line in the **Output** section. Then write **nil** in Register R1.

### Step 5: Return
The program is done. The result is the value in Register R1.

### Step 6: Done
**STOP.** The program is complete.

---

## Method: factorial (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | n |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |
| R6 |  |  |
| R7 |  |  |

### Steps

Follow these steps IN ORDER when `factorial` is called.

#### Step 1.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 1.2: Copy a value
Copy the value from Register R1 (n) into Register R3.

#### Step 1.3: Store a number
Write the number **1** in Register R4.

#### Step 1.4: Call method
Call the method `<=` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 1.5: Conditional skip
Look at Register R3. If it is falsy (false or nil), skip to **Step 1.8**. Otherwise continue to the next step.

#### Step 1.6: Store a number
Write the number **1** in Register R3.

#### Step 1.7: Skip ahead
Skip ahead to **Step 1.14**.

#### Step 1.8: Copy a value
Copy the value from Register R1 (n) into Register R3.

#### Step 1.9: Copy a value
Copy the value from Register R1 (n) into Register R5.

#### Step 1.10: Store a number
Write the number **1** in Register R6.

#### Step 1.11: Call method
Call the method `-` on Register R5 with arguments R6. Write the result in Register R5.

#### Step 1.12: Call method
Call the method `factorial` on self with arguments R5. Write the result in Register R4.

#### Step 1.13: Call method
Call the method `*` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 1.14: Return
Return from this method. The result is the value in Register R3.