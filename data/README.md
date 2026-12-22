# Data

The data file is not included, because it was prepared for a university module.

The script expects a CSV with one row per report and these columns:

| Column | Meaning |
|---|---|
| `adverse_event_flag` | Outcome: `Y` = adverse event, `N` = product problem only |
| `health_professional` | Whether the reporter is a health professional |
| `report_source_codestr` | Who sent the report |
| `device_operatorstr` | Who was using the device |
| `single_use_flag` | `Y` = single-use, `N` = reusable |
| `device_availabilitystr` | Whether the device was available for evaluation |
| `patient_problems` | Patient problem flag (`Y` or `N`) |
| `device_class` | FDA risk class, 1 (low) to 3 (high) |
| `event_location` | Complexity tier, 1 (low) to 5 (high), recoded for the module |

Original reports are public in the [FDA MAUDE database](https://www.accessdata.fda.gov/scripts/cdrh/cfdocs/cfmaude/search.cfm). Some columns were recoded for the module, so a direct MAUDE download will not match this format.
