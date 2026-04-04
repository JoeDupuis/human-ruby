# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | cat |  |
| R2 | dog |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |
| R6 |  |  |

### Constants
| # | Value |
|---|-------|
| L[0] | Cat |
| L[1] | Meow |
| L[2] | Dog |
| L[3] | Woof |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Clear a register
Write **nil** (nothing/empty) in Register R3.

### Step 2: Clear a register
Write **nil** (nothing/empty) in Register R4.

### Step 3: Define class
Begin defining a class called `Animal`. Store it in Register R3.

### Step 4: Execute class body
Run the class body instructions in **Section 1**.

### Step 5: Read constant
Read the constant **Animal** and write its value in Register R3.

### Step 6: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

### Step 7: Store text
Look up Constant #1 in the Constants table. Write a copy of that text in Register R5.

### Step 8: Call method
Call the method `new` on Register R3 with arguments R4, R5. Write the result in Register R3.

### Step 9: Copy a value
Copy the value from Register R3 into Register R1 (cat).

### Step 10: Read constant
Read the constant **Animal** and write its value in Register R3.

### Step 11: Store text
Look up Constant #2 in the Constants table. Write a copy of that text in Register R4.

### Step 12: Store text
Look up Constant #3 in the Constants table. Write a copy of that text in Register R5.

### Step 13: Call method
Call the method `new` on Register R3 with arguments R4, R5. Write the result in Register R3.

### Step 14: Copy a value
Copy the value from Register R3 into Register R2 (dog).

### Step 15: Copy a value
Copy the value from Register R1 (cat) into Register R3.

### Step 16: Call method
Call the method `speak` on Register R3 with no arguments. Write the result in Register R3.

### Step 17: Copy a value
Copy the value from Register R2 (dog) into Register R3.

### Step 18: Call method
Call the method `speak` on Register R3 with no arguments. Write the result in Register R3.

### Step 19: Return
The program is done. The result is the value in Register R3.

### Step 20: Done
**STOP.** The program is complete.

---

## Class: Animal (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (Animal) |

### Steps

Follow these steps IN ORDER to set up the `Animal` class.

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
| R2 | sound |  |
| R3 |  |  |
| R4 |  |  |

### Steps

Follow these steps IN ORDER when `initialize` is called.

#### Step 2.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 2.2: Copy a value
Copy the value from Register R1 (name) into Register R4.

#### Step 2.3: Set instance variable
Set the instance variable **@name** to the value in Register R4.

#### Step 2.4: Copy a value
Copy the value from Register R2 (sound) into Register R4.

#### Step 2.5: Set instance variable
Set the instance variable **@sound** to the value in Register R4.

#### Step 2.6: Return
Return from this method. The result is the value in Register R4.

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
| L[0] |  says  |

### Steps

Follow these steps IN ORDER when `speak` is called.

#### Step 3.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 3.2: Read instance variable
Read the instance variable **@name** and write its value in Register R3.

#### Step 3.3: Store text
Look up Constant #0 in the Constants table. Write a copy of that text in Register R4.

#### Step 3.4: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 3.5: Read instance variable
Read the instance variable **@sound** and write its value in Register R4.

#### Step 3.6: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 3.7: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

#### Step 3.8: Return
Return from this method. The result is the value in Register R2.