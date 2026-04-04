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
| R5 |  |  |

### Output
(Write any program output here, one line per puts/print call)

## Instructions

Follow these steps IN ORDER. After each step, update the Registers table.

### Step 1: Define method
Define a method called `double`. Its instructions are in **Section 1** below.

### Step 2: Define method
Define a method called `square`. Its instructions are in **Section 2** below.

### Step 3: Store a number
Write the number **5** in Register R3.

### Step 4: Call method
Call the method `double` on self with arguments R3. Write the result in Register R2.

### Step 5: Display
Read the value in Register R2. Write it on a new line in the **Output** section. Then write **nil** in Register R1.

### Step 6: Store a number
Write the number **4** in Register R3.

### Step 7: Call method
Call the method `square` on self with arguments R3. Write the result in Register R2.

### Step 8: Display
Read the value in Register R2. Write it on a new line in the **Output** section. Then write **nil** in Register R1.

### Step 9: Store a number
Write the number **3** in Register R4.

### Step 10: Call method
Call the method `square` on self with arguments R4. Write the result in Register R3.

### Step 11: Call method
Call the method `double` on self with arguments R3. Write the result in Register R2.

### Step 12: Display
Read the value in Register R2. Write it on a new line in the **Output** section. Then write **nil** in Register R1.

### Step 13: Return
The program is done. The result is the value in Register R1.

### Step 14: Done
**STOP.** The program is complete.

---

## Method: double (Section 1)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | x |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Steps

Follow these steps IN ORDER when `double` is called.

#### Step 1.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 1.2: Copy a value
Copy the value from Register R1 (x) into Register R3.

#### Step 1.3: Store a number
Write the number **2** in Register R4.

#### Step 1.4: Call method
Call the method `*` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 1.5: Return
Return from this method. The result is the value in Register R3.

---

## Method: square (Section 2)

### Registers
| Register | Name | Value |
|----------|------|-------|
| R0 | self |  |
| R1 | x |  |
| R2 |  |  |
| R3 |  |  |
| R4 |  |  |
| R5 |  |  |

### Steps

Follow these steps IN ORDER when `square` is called.

#### Step 2.1: Set up arguments
Set up the method arguments. (The arguments are already in the correct registers.)

#### Step 2.2: Copy a value
Copy the value from Register R1 (x) into Register R3.

#### Step 2.3: Copy a value
Copy the value from Register R1 (x) into Register R4.

#### Step 2.4: Call method
Call the method `*` on Register R3 with arguments R4. Write the result in Register R3.

#### Step 2.5: Return
Return from this method. The result is the value in Register R3.