package flixel.graphics.tile;

import flixel.FlxCamera;
import flixel.FlxG;
import flixel.graphics.FlxGraphic;
import flixel.graphics.frames.FlxFrame;
import flixel.graphics.tile.FlxDrawBaseItem.FlxDrawItemType;
import flixel.system.FlxAssets.FlxShader;
import flixel.math.FlxMatrix;
import openfl.geom.ColorTransform;
import openfl.display.ShaderParameter;
import openfl.Vector;

class FlxDrawQuadsItem extends FlxDrawBaseItem<FlxDrawQuadsItem>
{
	static inline var VERTICES_PER_QUAD = #if (openfl >= "8.5.0") 4 #else 6 #end;
	static inline var MAX_REPORTED_DEAD_GRAPHICS:Int = 64;

	static var _reportedDeadKeys:Map<String, Bool> = null;
	static var _reportedDeadCount:Int = 0;

	/** Total invalid quad batches dropped since boot (useful in diagnostics). */
	public static var droppedBatchCount(default, null):Int = 0;

	public var shader:FlxShader;

	var rects:Vector<Float>;
	var transforms:Vector<Float>;
	var alphas:Array<Float>;
	var colorMultipliers:Array<Float>;
	var colorOffsets:Array<Float>;

	public function new()
	{
		super();
		type = FlxDrawItemType.TILES;
		rects = new Vector<Float>();
		transforms = new Vector<Float>();
		alphas = [];
	}

	override public function reset():Void
	{
		super.reset();
		rects.length = 0;
		transforms.length = 0;
		alphas.splice(0, alphas.length);
		if (colorMultipliers != null)
			colorMultipliers.splice(0, colorMultipliers.length);
		if (colorOffsets != null)
			colorOffsets.splice(0, colorOffsets.length);
	}

	override public function dispose():Void
	{
		super.dispose();
		rects = null;
		transforms = null;
		alphas = null;
		colorMultipliers = null;
		colorOffsets = null;
	}

	override public function addQuad(frame:FlxFrame, matrix:FlxMatrix, ?transform:ColorTransform):Void
	{
		var rect = frame.frame;
		rects.push(rect.x);
		rects.push(rect.y);
		rects.push(rect.width);
		rects.push(rect.height);

		transforms.push(matrix.a);
		transforms.push(matrix.b);
		transforms.push(matrix.c);
		transforms.push(matrix.d);
		transforms.push(matrix.tx);
		transforms.push(matrix.ty);

		var alphaMultiplier = transform != null ? transform.alphaMultiplier : 1.0;
		for (i in 0...VERTICES_PER_QUAD)
			alphas.push(alphaMultiplier);

		if (colored || hasColorOffsets)
		{
			if (colorMultipliers == null)
				colorMultipliers = [];

			if (colorOffsets == null)
				colorOffsets = [];

			for (i in 0...VERTICES_PER_QUAD)
			{
				if (transform != null)
				{
					colorMultipliers.push(transform.redMultiplier);
					colorMultipliers.push(transform.greenMultiplier);
					colorMultipliers.push(transform.blueMultiplier);

					colorOffsets.push(transform.redOffset);
					colorOffsets.push(transform.greenOffset);
					colorOffsets.push(transform.blueOffset);
					colorOffsets.push(transform.alphaOffset);
				}
				else
				{
					colorMultipliers.push(1);
					colorMultipliers.push(1);
					colorMultipliers.push(1);

					colorOffsets.push(0);
					colorOffsets.push(0);
					colorOffsets.push(0);
					colorOffsets.push(0);
				}

				colorMultipliers.push(1);
			}
		}
	}

	#if !flash
	override public function render(camera:FlxCamera):Void
	{
		if (rects.length == 0)
			return;

		if (isBackingGraphicDead())
		{
			reportDeadBackingGraphic();
			dropBatch();
			return;
		}
		
		final shader = shader != null ? shader : graphics.shader;
		shader.bitmap.input = graphics.bitmap;
		shader.bitmap.filter = (#if CODENAME_ENGINE_COMPAT FlxG.enableAntialiasing && #end (camera.antialiasing || antialiasing)) ? LINEAR : NEAREST;
		shader.alpha.value = alphas;

		if (colored || hasColorOffsets)
		{
			shader.colorMultiplier.value = colorMultipliers;
			shader.colorOffset.value = colorOffsets;
		}

		setParameterValue(shader.hasTransform, true);
		setParameterValue(shader.hasColorTransform, colored || hasColorOffsets);

		#if (openfl > "8.7.0")
		camera.canvas.graphics.overrideBlendMode(blend);
		#end
		camera.canvas.graphics.beginShaderFill(shader);
		camera.canvas.graphics.drawQuads(rects, null, transforms);
		super.render(camera);
	}

	inline function isBackingGraphicDead():Bool
	{
		if (graphics == null || graphics.isDestroyed)
			return true;
		if (graphics.bitmap == null)
			return true;
		return false;
	}

	/**
	 * Clears this batch while keeping `next` / `nextTyped` intact so `FlxCamera.render()`
	 * continues walking the rest of the frame's draw stack.
	 */
	function dropBatch():Void
	{
		droppedBatchCount++;
		rects.length = 0;
		transforms.length = 0;
		alphas.splice(0, alphas.length);
		if (colorMultipliers != null)
			colorMultipliers.splice(0, colorMultipliers.length);
		if (colorOffsets != null)
			colorOffsets.splice(0, colorOffsets.length);
		graphics = null;
	}

	function reportDeadBackingGraphic():Void
	{
		if (_reportedDeadCount >= MAX_REPORTED_DEAD_GRAPHICS)
			return;
		if (_reportedDeadKeys == null)
			_reportedDeadKeys = new Map<String, Bool>();

		var keyLabel:String = '<null>';
		var w:Int = 0;
		var h:Int = 0;
		if (graphics != null)
		{
			if (graphics.key != null)
				keyLabel = graphics.key;
			else if (graphics.destroyedKey != null)
				keyLabel = graphics.destroyedKey;
			else if (graphics.assetsKey != null)
				keyLabel = graphics.assetsKey;
			else
				keyLabel = '<unnamed>';

			w = graphics.width;
			h = graphics.height;
		}

		var dedupKey:String = '$keyLabel|${w}x${h}';
		if (_reportedDeadKeys.exists(dedupKey))
			return;
		_reportedDeadKeys.set(dedupKey, true);
		_reportedDeadCount++;

		var detail:String = 'graphic="$keyLabel", ${w}x${h}';
		if (graphics != null)
			detail += ', isDestroyed=${graphics.isDestroyed}, useCount=${graphics.useCount}, persist=${graphics.persist}';

		var msg:String = '[FlxDrawQuadsItem] Dropped invalid quad batch ($detail)';
		trace(msg);
		FlxG.log.warn(msg);
	}

	inline function setParameterValue(parameter:ShaderParameter<Bool>, value:Bool):Void
	{
		if (parameter.value == null)
			parameter.value = [];
		parameter.value[0] = value;
	}
	#end
}
