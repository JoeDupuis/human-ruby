# Ruby Program Worksheet

## Your Workspace

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (main) |
| R1 | calc |  |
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
Begin defining a class called `Calculator`. Store it in Register R2.

### Step 4: Execute class body
Run the class body instructions in **Section 1**.

### Step 5: Read constant
Read the constant **Calculator** and write its value in Register R2.

### Step 6: Call method
Call the method `new` on Register R2 with no arguments. Write the result in Register R2.

### Step 7: Copy a value
Copy the value from Register R2 into Register R1 (calc).

### Step 8: Copy a value
Copy the value from Register R1 (calc) into Register R2.

### Step 9: Store a number
Write the number **10** in Register R3.

### Step 10: Call method
Call the method `add` on Register R2 with arguments R3. Write the result in Register R2.

### Step 11: Copy a value
Copy the value from Register R1 (calc) into Register R2.

### Step 12: Store a number
Write the number **5** in Register R3.

### Step 13: Call method
Call the method `add` on Register R2 with arguments R3. Write the result in Register R2.

### Step 14: Copy a value
Copy the value from Register R1 (calc) into Register R2.

### Step 15: Store a number
Write the number **3** in Register R3.

### Step 16: Call method
Call the method `subtract` on Register R2 with arguments R3. Write the result in Register R2.

### Step 17: Copy a value
Copy the value from Register R1 (calc) into Register R3.

### Step 18: Call method
Call the method `result` on Register R3 with no arguments. Write the result in Register R3.

### Step 19: Display
Read the value in Register R3. Write it on a new line in the **Output** section. Then write **nil** in Register R2.

### Step 20: Return
The program is done. The result is the value in Register R2.

### Step 21: Done
**STOP.** The program is complete.

---

## Class: Calculator (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self | (Calculator) |

### Steps

Follow these steps IN ORDER to set up the `Calculator` class.

#### Step 1.1: Define method
Define a method called `initialize`. Its instructions are in **Section 2** below.

#### Step 1.2: Define method
Define a method called `add`. Its instructions are in **Section 3** below.

#### Step 1.3: Define method
Define a method called `subtract`. Its instructions are in **Section 4** below.

#### Step 1.4: Define method
Define a method called `result`. Its instructions are in **Section 5** below.

#### Step 1.5: Done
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
Set the instance variable **@result** to the value in Register R2.

#### Step 2.4: Return
Return from this method. The result is the value in Register R2.

---

## Method: add (Section 3)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | n |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Steps

Follow these steps IN ORDER when `add` is called.

#### Step 3.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 3.2: Read instance variable
Read the instance variable **@result** and write its value in Register R3.

#### Step 3.3: Copy a value
Copy the value from Register R1 (n) into Register R4.

#### Step 3.4: Call method
Call the method `+` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 3.5: Set instance variable
Set the instance variable **@result** to the value in Register R3.

#### Step 3.6: Return
Return from this method. The result is the value in Register R3.

---

## Method: subtract (Section 4)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | n |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Steps

Follow these steps IN ORDER when `subtract` is called.

#### Step 4.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 4.2: Read instance variable
Read the instance variable **@result** and write its value in Register R3.

#### Step 4.3: Copy a value
Copy the value from Register R1 (n) into Register R4.

#### Step 4.4: Call method
Call the method `-` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 4.5: Set instance variable
Set the instance variable **@result** to the value in Register R3.

#### Step 4.6: Return
Return from this method. The result is the value in Register R3.

---

## Method: result (Section 5)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 |  |  |
| R2 |  |  |

### Steps

Follow these steps IN ORDER when `result` is called.

#### Step 5.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 5.2: Read instance variable
Read the instance variable **@result** and write its value in Register R2.

#### Step 5.3: Return
Return from this method. The result is the value in Register R2.