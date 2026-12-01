-- Database changes for PayPro.
-- Every deploy runs this whole file, so every statement must be safe to run again.
-- Add new changes at the bottom.

-- Supplier GST enable/disable
ALTER TABLE suppliers ADD COLUMN IF NOT EXISTS gst_enabled BOOLEAN NOT NULL DEFAULT true;
UPDATE suppliers SET gst_enabled = false
 WHERE gst_enabled AND (gstin IS NULL OR TRIM(gstin) = '');

-- Supplier type: Employee
INSERT INTO parameter_details (parameterid, parameterno, parametervalues, code, displayorder)
VALUES (4, 5, 'Employee', 'EMPLOYEE', 5)
ON CONFLICT (parameterid, parameterno) DO UPDATE
  SET parametervalues = EXCLUDED.parametervalues,
      code            = EXCLUDED.code,
      displayorder    = EXCLUDED.displayorder;
