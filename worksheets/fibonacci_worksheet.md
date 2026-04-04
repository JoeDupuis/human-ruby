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
Define a method called `fib`. Its instructions are in **Section 1** below.

### Step 2: Store a number
Write the number **10** in Register R3.

### Step 3: Call method
Call the method `fib` on self with arguments R3. Write the result in Register R2.

### Step 4: Display
Read the value in Register R2. Write it on a new line in the **Output** section. Then write **nil** in Register R1.

### Step 5: Return
The program is done. The result is the value in Register R1.

### Step 6: Done
**STOP.** The program is complete.

---

## Method: fib (Section 1)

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

Follow these steps IN ORDER when `fib` is called.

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

#### Step 1.6: Copy a value
Copy the value from Register R1 (n) into Register R3.

#### Step 1.7: Skip ahead
Skip ahead to **Step 1.17**.

#### Step 1.8: Copy a value
Copy the value from Register R1 (n) into Register R4.

#### Step 1.9: Store a number
Write the number **1** in Register R5.

#### Step 1.10: Call method
Call the method `-` on Register R4 with arguments R5. Write the result in Register R4.

#### Step 1.11: Call method
Call the method `fib` on self with arguments R4. Write the result in Register R3.

#### Step 1.12: Copy a value
Copy the value from Register R1 (n) into Register R5.

#### Step 1.13: Store a number
Write the number **2** in Register R6.

#### Step 1.14: Call method
Call the method `-` on Register R5 with arguments R6. Write the result in Register R5.

#### Step 1.15: Call method
Call the method `fib` on self with arguments R5. Write the result in Register R4.

#### Step 1.16: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 1.17: Return
Return from this method. The result is the value in Register R3.