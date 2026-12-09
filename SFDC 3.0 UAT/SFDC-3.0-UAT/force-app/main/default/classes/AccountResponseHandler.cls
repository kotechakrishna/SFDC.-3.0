public class AccountResponseHandler {
    // ET_RETURN types that mean something failed in SAP (S/I/W are informational)
    private static final Set<String> ERROR_TYPES = new Set<String>{ 'E', 'A' };

    public static string handleSAPResponse(String jsonResponse, Id accountId) {
        return handleSAPResponse(jsonResponse, accountId, false);
    }

    // isUpdate = true when the Update_customer interface was called (Account already has an SAP code)
    //
    // CUSTOMER_CODE and ET_RETURN are applied independently:
    //  - CUSTOMER_CODE returned  -> saved on the Account (even when SAP also reports errors, e.g. a Sales Area
    //                               or other child record failed). A Branch create still moves to Activation Pending.
    //  - CUSTOMER_CODE blank     -> create: Account code is cleared; update: the existing code is kept.
    //  - E/A messages in ET_RETURN -> all of them are stored in SAP Error; no errors clears SAP Error.
    public static string handleSAPResponse(String jsonResponse, Id accountId, Boolean isUpdate) {
        String message = '';
        try {
            System.debug('jsonResponse: '+jsonResponse);
            // SAP/CPI may return the raw RFC XML response instead of JSON; convert it to the same map shape
            Map<String, Object> sapResponse = isXml(jsonResponse)
                ? parseXmlResponse(jsonResponse)
                : (Map<String, Object>) JSON.deserializeUntyped(jsonResponse);
            System.debug('response MAP: '+sapResponse);
            Map <string, object> jsonResponse1 = (Map<String, Object>) sapResponse.get('Response');
            String returnedCode = jsonResponse1.get('CUSTOMER_CODE') == null ? '' : String.valueOf(jsonResponse1.get('CUSTOMER_CODE')).trim();
            AccountResponseWrapper wrapper = new AccountResponseWrapper(returnedCode, (Object)jsonResponse1.get('ET_RETURN'));
            System.debug('response wrapper: '+wrapper);

            Account acc = [SELECT Id, AccountNumber, SAP_Error__c, Record_Type_Name__c, Accout_Status__c FROM Account WHERE Id = :accountId LIMIT 1];  //Modified for status
            System.debug('Acc: '+acc);

            Boolean hasCode = String.isNotBlank(returnedCode);
            String errorText = String.join(errorMessages(wrapper), '\n');
            Boolean hasErrors = String.isNotBlank(errorText);

            // Customer Code: take what SAP returns; a failed create leaves it blank, a failed update keeps the existing code
            if (hasCode) {
                acc.AccountNumber = returnedCode;
            } else if (!isUpdate) {
                acc.AccountNumber = null;
            }

            // SAP Error: every error SAP returned, or cleared when there are none
            acc.SAP_Error__c = hasErrors ? errorText.abbreviate(Account.SAP_Error__c.getDescribe().getLength()) : null;

            // Child-record errors must not block activation: a created Branch with a code is Activation Pending
            if (!isUpdate && hasCode && acc.Record_Type_Name__c == 'Branch') {
                acc.Accout_Status__c = 'Activation Pending';
            }

            String action = isUpdate ? 'updated' : 'created';
            if (hasCode && hasErrors) {
                message = 'Warning: SAP customer ' + action + ' ' + returnedCode + ', but SAP reported errors: ' + errorText;
            } else if (hasErrors) {
                message = 'Error: ' + errorText;
            } else if (hasCode || isUpdate) {
                message = 'Success: SAP customer ' + action + ' ' + acc.AccountNumber;
            } else {
                message = 'Error: SAP did not return a Customer Code.';
                acc.SAP_Error__c = 'SAP did not return a Customer Code.';
            }

            // Save the account record
            Database.SaveResult[] srList = Database.update(new List<Account>{ acc }, false);
            for (Database.SaveResult sr : srList) {
                if (sr.isSuccess()) {
                    System.debug('Successfully updated account. Account ID: ' + sr.getId());
                } else {
                    for(Database.Error err : sr.getErrors()) {
                        System.debug(err.getStatusCode() + ': ' + err.getMessage() + ' fields: ' + err.getFields());
                        message = 'Failed to update: ' + err.getMessage();
                    }
                }
            }
        } catch (Exception e) {
            System.debug('Error handling SAP Response: ' + e.getMessage());
            message = 'Error handling SAP Response: ' + e.getMessage();
        }
        return message;
    }

    // Messages of the E/A rows in ET_RETURN (a row without a TYPE is treated as an error, as before)
    private static List<String> errorMessages(AccountResponseWrapper wrapper) {
        List<String> messages = new List<String>();
        if (!(wrapper.Response.ET_RETURN instanceof AccountResponseWrapper.ET_RETURN)) {
            return messages;
        }
        AccountResponseWrapper.ET_RETURN etReturn = (AccountResponseWrapper.ET_RETURN) wrapper.Response.ET_RETURN;
        Set<String> seen = new Set<String>();
        for (AccountResponseWrapper.Item item : etReturn.items) {
            String type = item.TYPE == null ? '' : item.TYPE.trim().toUpperCase();
            if ((String.isBlank(type) || ERROR_TYPES.contains(type)) && String.isNotBlank(item.MESSAGE)
                    && seen.add(item.MESSAGE.trim())) {
                messages.add(item.MESSAGE.trim());
            }
        }
        return messages;
    }

    private static Boolean isXml(String body) {
        return String.isNotBlank(body) && body.trim().startsWith('<');
    }

    // Converts e.g. <n0:ZGBSDFM_SFDC_BP_CREATEResponse><CUSTOMER_CODE>..</CUSTOMER_CODE><ET_RETURN/></n0:...>
    // into {'Response' => {'CUSTOMER_CODE' => .., 'ET_RETURN' => '' | {'item' => [{..}, ..]}}}
    // All ET_RETURN rows are kept, error/abort rows first.
    @TestVisible
    private static Map<String, Object> parseXmlResponse(String body) {
        Dom.Document doc = new Dom.Document();
        doc.load(body.trim());
        Dom.XmlNode root = doc.getRootElement();

        Dom.XmlNode customerCodeNode = findElement(root, 'CUSTOMER_CODE');
        Dom.XmlNode etReturnNode = findElement(root, 'ET_RETURN');

        Object etReturn = '';
        if (etReturnNode != null) {
            List<Object> errorItems = new List<Object>();
            List<Object> otherItems = new List<Object>();
            for (Dom.XmlNode item : etReturnNode.getChildElements()) {
                if (item.getName() != 'item') continue;
                Map<String, Object> itemMap = new Map<String, Object>();
                for (Dom.XmlNode field : item.getChildElements()) {
                    itemMap.put(field.getName(), field.getText());
                }
                String type = (String) itemMap.get('TYPE');
                if (type == 'E' || type == 'A') {
                    errorItems.add(itemMap);
                } else {
                    otherItems.add(itemMap);
                }
            }
            errorItems.addAll(otherItems);
            if (!errorItems.isEmpty()) {
                etReturn = new Map<String, Object>{ 'item' => errorItems };
            }
        }

        Map<String, Object> response = new Map<String, Object>{
            'CUSTOMER_CODE' => customerCodeNode != null ? customerCodeNode.getText() : '',
            'ET_RETURN' => etReturn
        };
        return new Map<String, Object>{ 'Response' => response };
    }

    // Depth-first search by local name so SOAP envelopes / namespace prefixes don't matter
    private static Dom.XmlNode findElement(Dom.XmlNode node, String name) {
        if (node.getName() == name) return node;
        for (Dom.XmlNode child : node.getChildElements()) {
            Dom.XmlNode found = findElement(child, name);
            if (found != null) return found;
        }
        return null;
    }

}