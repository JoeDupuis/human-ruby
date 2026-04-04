# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | c |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Clear a register
Write **nil** (nothing/empty) in Register R2.

### Step 2: Clear a register
Write **nil** (nothing/empty) in Register R3.

### Step 3: Define class
Begin defining a class called `Counter`. Store it in Register R2.

### Step 4: Execute class body
Run the class body instructions in **Section 1**.

### Step 5: Read constant
Read the constant **Counter** and write its value in Register R2.

### Step 6: Call method
Call the method `new` on Register R2 with no arguments. Write the result in Register R2.

### Step 7: Copy a value
Copy the value from Register R2 into Register R1 (c).

### Step 8: Copy a value
Copy the value from Register R1 (c) into Register R2.

### Step 9: Call method
Call the method `inc` on Register R2 with no arguments. Write the result in Register R2.

### Step 10: Copy a value
Copy the value from Register R1 (c) into Register R2.

### Step 11: Call method
Call the method `inc` on Register R2 with no arguments. Write the result in Register R2.

### Step 12: Copy a value
Copy the value from Register R1 (c) into Register R2.

### Step 13: Call method
Call the method `inc` on Register R2 with no arguments. Write the result in Register R2.

### Step 14: Copy a value
Copy the value from Register R1 (c) into Register R3.

### Step 15: Call method
Call the method `value` on Register R3 with no arguments. Write the result in Register R3.

### Step 16: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 17: Return
The program is done. The result is the value in Register R2.

### Step 18: Done
**STOP.** The program is complete.

---

## Class: Counter (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (Counter) |

### Steps

Follow these steps IN ORDER to set up the `Counter` class.

#### Step 1.1: Define method
Define a method called `initialize`. Its instructions are in **Section 2** below.

#### Step 1.2: Define method
Define a method called `inc`. Its instructions are in **Section 3** below.

#### Step 1.3: Define method
Define a method called `value`. Its instructions are in **Section 4** below.

#### Step 1.4: Done
Done defining the class.

---

## Method: initialize (Section 2)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 |  |  |
| R2 |  |  |

### Steps

Follow these steps IN ORDER when `initialize` is called.

#### Step 2.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 2.2: Store a number
Write the number **0** in Register R2.

#### Step 2.3: Set instance variable
Set the instance variable **@count** to the value in Register R2.

#### Step 2.4: Return
Return from this method. The result is the value in Register R2.

---

## Method: inc (Section 3)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 |  |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |

### Steps

Follow these steps IN ORDER when `inc` is called.

#### Step 3.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 3.2: Read instance variable
Read the instance variable **@count** and write its value in Register R2.

#### Step 3.3: Store a number
Write the number **1** in Register R3.

#### Step 3.4: Call method
Call the method `+` on Register R2 with arguments R3. Write the result in Register R2.

#### Step 3.5: Set instance variable
Set the instance variable **@count** to the value in Register R2.

#### Step 3.6: Return
Return from this method. The result is the value in Register R2.

---

## Method: value (Section 4)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 |  |  |
| R2 |  |  |

### Steps

Follow these steps IN ORDER when `value` is called.

#### Step 4.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 4.2: Read instance variable
Read the instance variable **@count** and write its value in Register R2.

#### Step 4.3: Return
Return from this method. The result is the value in Register R2.