# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | rex |  |
| R2 | fido |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Rex |
| L[1] | Fido |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Clear a register
Write **nil** (nothing/empty) in Register R3.

### Step 2: Clear a register
Write **nil** (nothing/empty) in Register R4.

### Step 3: Define class
Begin defining a class called `Dog`. Store it in Register R3.

### Step 4: Execute class body
Run the class body instructions in **Section 1**.

### Step 5: Read constant
Read the constant **Dog** and write its value in Register R3.

### Step 6: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

### Step 7: Call method
Call the method `new` on Register R3 with arguments R4. Write the result in Register R3.

### Step 8: Copy a value
Copy the value from Register R3 into Register R1 (rex).

### Step 9: Copy a value
Copy the value from Register R1 (rex) into Register R3.

### Step 10: Call method
Call the method `speak` on Register R3 with no arguments. Write the result in Register R3.

### Step 11: Read constant
Read the constant **Dog** and write its value in Register R3.

### Step 12: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R4.

### Step 13: Call method
Call the method `new` on Register R3 with arguments R4. Write the result in Register R3.

### Step 14: Copy a value
Copy the value from Register R3 into Register R2 (fido).

### Step 15: Copy a value
Copy the value from Register R2 (fido) into Register R3.

### Step 16: Call method
Call the method `speak` on Register R3 with no arguments. Write the result in Register R3.

### Step 17: Return
The program is done. The result is the value in Register R3.

### Step 18: Done
**STOP.** The program is complete.

---

## Class: Dog (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (Dog) |

### Steps

Follow these steps IN ORDER to set up the `Dog` class.

#### Step 1.1: Define method
Define a method called `initialize`. Its instructions are in **Section 2** below.

#### Step 1.2: Define method
Define a method called `speak`. Its instructions are in **Section 3** below.

#### Step 1.3: Done
Done defining the class.

---

## Method: initialize (Section 2)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | name |  |
| R2 |  |  |
| R3 |  |  |

### Steps

Follow these steps IN ORDER when `initialize` is called.

#### Step 2.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 2.2: Copy a value
Copy the value from Register R1 (name) into Register R3.

#### Step 2.3: Set instance variable
Set the instance variable **@name** to the value in Register R3.

#### Step 2.4: Return
Return from this method. The result is the value in Register R3.

---

## Method: speak (Section 3)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 |  |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Woof! I'm  |

### Steps

Follow these steps IN ORDER when `speak` is called.

#### Step 3.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 3.2: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R3.

#### Step 3.3: Read instance variable
Read the instance variable **@name** and write its value in Register R4.

#### Step 3.4: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 3.5: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

#### Step 3.6: Return
Return from this method. The result is the value in Register R2.