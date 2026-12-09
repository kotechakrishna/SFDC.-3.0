global class AccountAddressBatch implements Database.Batchable<SObject>, Database.Stateful {
    
    // Define the query to select accounts with a non-null Address.Street
    global Database.QueryLocator start(Database.BatchableContext bc) {
        return Database.getQueryLocator([
            SELECT Id, BillingStreet
            FROM Account
            WHERE BillingStreet != null
        ]);
    }
    
    // Process each batch of records
    global void execute(Database.BatchableContext bc, List<SObject> scope) {
        List<Account> accountsToUpdate = new List<Account>();
        
        for (SObject record : scope) {
            Account acc = (Account)record;
            AddressParts transformedAddress = transformAddress(acc.BillingStreet);
            
            // Update account fields
            acc.Address_Line_1__c = transformedAddress.Add1;
            acc.Address_Line_2__c = transformedAddress.Add2;
            acc.Address_Line_3__c = transformedAddress.Add3;
            
            accountsToUpdate.add(acc);
        }
        
        // Perform the update
        if (!accountsToUpdate.isEmpty()) {
            update accountsToUpdate;
        }
    }
    
    global void finish(Database.BatchableContext bc) {
        // Optional: Add any post-processing logic here
        System.debug('Batch processing completed.');
    }
    
    // Helper class to hold address parts
    public class AddressParts {
        public String Add1;
        public String Add2;
        public String Add3;
        
        public AddressParts(String add1, String add2, String add3) {
            this.Add1 = add1;
            this.Add2 = add2;
            this.Add3 = add3;
        }
    }
    
    // Helper method to transform the street address into separate fields
    public static AddressParts transformAddress(String streetAddress) {
        if (streetAddress == null) {
            return new AddressParts('', '', '');
        }
        
        List<String> words = streetAddress.split('\\s+');
        String add1 = '';
        String add2 = '';
        String add3 = '';
        
        for (String word : words) {
            // Determine which field to add the current word to
            if (add1.length() + word.length() <= 60) {
                add1+=word;
                add1+=' ';
                
            } else if (add2.length() + word.length() <= 40) {
                add2+=word;
                add2+=' ';
            } else if (add3.length() + word.length() <= 40) {
                add3+=word;
                add3+=' ';
            } else {
                // Word can't fit in any fields, break the loop
                break;
            }
        }
        
        // Trim any trailing spaces
        String add1Str = add1.toString().trim();
        String add2Str = add2.toString().trim();
        String add3Str = add3.toString().trim();
        
        // If address exceeds 178 characters, replace additional characters in Add3 with ".."
        if ((add1Str.length() + add2Str.length() + add3Str.length() > 138) || streetAddress.length()>138) {
            add3Str = add3Str.substring(0, Math.min(add3Str.length(), 38)) + '..';
        }
        
        return new AddressParts(add1Str, add2Str, add3Str);
    }
}

// To execute the batch class, use the following line in Execute Anonymous:
//Database.executeBatch(new AccountAddressBatch(), 200);



/*global class AccountAddressBatch implements Database.Batchable<SObject>, Database.Stateful {

global Database.QueryLocator start(Database.BatchableContext bc) {
return Database.getQueryLocator([
SELECT Id, Street__c
FROM Account
WHERE Street__c != null
]);
}

global void execute(Database.BatchableContext bc, List<SObject> scope) {
List<Account> accountsToUpdate = new List<Account>();

for (SObject record : scope) {
Account acc = (Account)record;
AddressParts transformedAddress = transformAddress(acc.Street__c);

// Update account fields
acc.Address_Line_1__c = transformedAddress.Add1;
acc.Address_Line_2__c = transformedAddress.Add2;
acc.Address_Line_3__c = transformedAddress.Add3;

accountsToUpdate.add(acc);
}

// Perform the update
if (!accountsToUpdate.isEmpty()) {
update accountsToUpdate;
}
}

global void finish(Database.BatchableContext bc) {
System.debug('Batch processing completed.');
}

public class AddressParts {
public String Add1;
public String Add2;
public String Add3;

public AddressParts(String add1, String add2, String add3) {
this.Add1 = add1;
this.Add2 = add2;
this.Add3 = add3;
}
}

public static AddressParts transformAddress(String streetAddress) {
if (streetAddress == null) {
return new AddressParts('', '', '');
}

List<String> words = streetAddress.split('\\s+');
String add1 = '';
String add2 = '';
String add3 = '';

for (String word : words) {
// Determine which field to add the current word to
if (add1.length() + word.length() + 1 <= 60) { // +1 for space
add1 += word + ' ';
} else if (add2.length() + word.length() + 1 <= 60) {
add2 += word + ' ';
} else if (add3.length() + word.length() + 1 <= 60) {
add3 += word + ' ';
} else {
// Word can't fit in any fields, break the loop
break;
}
}

// Trim any trailing spaces
String add1Str = add1.trim();
String add2Str = add2.trim();
String add3Str = add3.trim();

// If address exceeds 178 characters, replace additional characters in Add3 with ".."
if (add1Str.length() + add2Str.length() + add3Str.length() > 178) {
add3Str = add3Str.substring(0, Math.min(add3Str.length(), 60)) + '..';
}

return new AddressParts(add1Str, add2Str, add3Str);
}
}*/