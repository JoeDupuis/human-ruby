# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 |  |  |
| R2 |  |  |
| R3 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | world |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Define method
Define a method called `greet`. Its instructions are in **Section 1** below.

### Step 2: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R2.

### Step 3: Call method
Call the method `greet` on self with arguments R2. Write the result in Register R1.

### Step 4: Return
The program is done. The result is the value in Register R1.

### Step 5: Done
**STOP.** The program is complete.

---

## Method: greet (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | name |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |
| R6 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Hi  |

### Steps

Follow these steps IN ORDER when `greet` is called.

#### Step 1.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 1.2: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

#### Step 1.3: Copy a value
Copy the value from Register R1 (name) into Register R5.

#### Step 1.4: Call method
Call the method `+` on Register R4 with arguments R5. Write the result in Register R4.

#### Step 1.5: Display
Read the value in Register R4. Write it on a new line in the **Output** section. Then write **nil** in Register R3.

#### Step 1.6: Return
Return from this method. The result is the value in Register R3.