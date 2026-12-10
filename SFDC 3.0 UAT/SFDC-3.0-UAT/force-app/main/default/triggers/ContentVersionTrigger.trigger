trigger ContentVersionTrigger on ContentVersion(after insert) {
  // acc-52: no files over the SAP sync limit (3 MB) on Accounts
  AccountFileSizeGuard.blockLargeAccountFiles(Trigger.new);
}