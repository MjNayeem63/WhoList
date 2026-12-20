import { forwardRef, useId } from 'react';
import { cn } from '../../lib/cn';

// Works with react-hook-form: <Input label="Email" error={errors.email?.message} {...register('email')} />
const Input = forwardRef(function Input({ label, error, hint, className, id, ...rest }, ref) {
  const autoId = useId();
  const inputId = id || autoId;
  const describedBy = error ? `${inputId}-error` : hint ? `${inputId}-hint` : undefined;

  return (
    <div className="space-y-1.5">
      {label && (
        <label htmlFor={inputId} className="block text-sm font-medium">
          {label}
        </label>
      )}
      <input
        ref={ref}
        id={inputId}
        aria-invalid={error ? 'true' : undefined}
        aria-describedby={describedBy}
        className={cn(
          'h-11 w-full rounded-xl border bg-surface px-3.5 text-sm placeholder:text-muted',
          'transition focus:border-brand focus:outline-none focus:ring-2 focus:ring-brand/30',
          error ? 'border-danger' : 'border-border',
          className
        )}
        {...rest}
      />
      {error ? (
        <p id={`${inputId}-error`} className="text-sm text-danger">
          {error}
        </p>
      ) : hint ? (
        <p id={`${inputId}-hint`} className="text-sm text-muted">
          {hint}
        </p>
      ) : null}
    </div>
  );
});

export default Input;
